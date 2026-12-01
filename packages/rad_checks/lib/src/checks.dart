/// The checks. Each compares records from the findings with records from the
/// impression and returns flags; none of them changes the text.
library;

import 'flag.dart';
import 'patterns.dart';
import 'pytext.dart';
import 'reader.dart';
import 'vocabulary.dart';

/// Checks one report for places where findings and impression do not agree.
///
/// [text] is the whole report; the impression is whatever follows the last
/// "Impression" heading. Without one, only the patient-sex and look-alike
/// checks run. [sex] is `'male'` or `'female'`; anything else and the
/// patient-sex check does not run. [vocabulary] widens the organ and finding
/// words the checks know; without it they use their own lists.
///
/// The checks compare wording only. They do not judge whether a finding is
/// clinically right and they do not see images.
List<CheckFlag> checkReport(String text, {String? sex, CheckVocabulary? vocabulary}) {
  final reader = Reader(vocabulary ?? CheckVocabulary.empty());
  final (findingsText, impressionText) = splitSections(text);
  final f = reader.sentences(findingsText);
  final i = reader.sentences(impressionText);
  final fr = reader.readRecords(f);
  final ir = reader.readRecords(i).records;
  return [
    if (i.isNotEmpty) ...[
      ..._checkLaterality(fr.records, ir, fr.organSides),
      ..._checkNegation(fr.records, ir),
      ..._checkNormalVsImpression(fr.records, ir, fr.mentioned),
      ..._checkMeasurements(f, i),
    ],
    if (sex == 'male' || sex == 'female') ..._checkSex(reader, [...f, ...i], sex!),
    ..._checkLookalikes([...f, ...i]),
  ];
}

bool _organsOk(String? a, String? b) => a == b || a == null || b == null;
bool _qualsOk(Set<String> a, Set<String> b) => a.isEmpty || b.isEmpty || a.intersection(b).isNotEmpty;

CheckFlag _flag(String check, Severity severity, String message, List<String> evidence) =>
    CheckFlag(check: check, severity: severity, message: message, evidence: evidence);

/// Drops a flag that repeats an earlier one: same check, same sentences.
List<CheckFlag> _dedupe(List<CheckFlag> flags) {
  final seen = <String>{};
  return [
    for (final f in flags)
      if (seen.add([f.check, ...f.evidence].join('\u0000'))) f,
  ];
}

/// Lesion level first: the same finding on the same organ sits on the other
/// side in the findings. Organ level as a fallback: the impression names a
/// side of an organ that the findings mention only on the other side.
List<CheckFlag> _checkLaterality(List<Record> fr, List<Record> ir, Map<String, Map<String, String>> fsides) {
  final flags = <CheckFlag>[];
  for (final i in ir) {
    if (!i.present || (i.side != 'left' && i.side != 'right') || i.concept == 'normal') continue;
    final same = [
      for (final f in fr)
        if (f.present && f.concept == i.concept && _organsOk(f.organ, i.organ) && f.side != null) f,
    ];
    final organSides = fsides[i.organ];
    if (same.isNotEmpty && !same.any((f) => sidesOk(f.side, i.side))) {
      final f = same.first;
      flags.add(_flag('laterality', Severity.high,
          "Impression puts '${i.word}' on the ${i.side}; the findings describe it on the ${f.side}.", [f.sent, i.sent]));
    } else if (same.isEmpty &&
        organSides != null &&
        !organSides.containsKey(i.side) &&
        !organSides.containsKey('both')) {
      final MapEntry(key: other, value: sent) = organSides.entries.first;
      flags.add(_flag(
          'laterality',
          Severity.high,
          'Impression refers to the ${i.side} ${i.organ}; the findings mention only the $other ${i.organ}.',
          [sent, i.sent]));
    }
  }
  return _dedupe(flags);
}

/// "No acute infarct" contradicts only an acute infarct; a denial with no
/// qualifier contradicts any.
bool _denialApplies(Record denier, Record asserter) =>
    denier.quals.isEmpty || denier.quals.intersection(asserter.quals).isNotEmpty;

const _looseConcepts = {'mass', 'cyst', 'thickening', 'calcification', 'enlargement', 'dilatation'};

/// Both directions. The impression states something the findings deny (and
/// never describe on a matching side), or the impression denies something the
/// findings describe on a matching side. Qualifiers sit on each finding.
List<CheckFlag> _checkNegation(List<Record> fr, List<Record> ir) {
  final flags = <CheckFlag>[];
  for (final i in ir) {
    if (i.concept == 'normal' || i.concept == 'abnormality') continue;
    final List<Record> rel;
    if (i.organ == null) {
      rel = _looseConcepts.contains(i.concept) ? [] : fr.where((f) => f.concept == i.concept).toList();
    } else {
      rel = fr.where((f) => f.concept == i.concept && f.organ == i.organ).toList();
    }
    final pres = rel.where((f) => f.present).toList();
    final absent = rel.where((f) => !f.present).toList();
    if (i.present) {
      final a = absent.where((f) => sidesOk(f.side, i.side) && _denialApplies(f, i)).toList();
      final explained = pres.any((f) => sidesOk(f.side, i.side) && _qualsOk(f.quals, i.quals));
      if (a.isNotEmpty && !explained) {
        flags.add(_flag('negation', Severity.high, "Findings deny '${a.first.word}' but the impression states it.",
            [a.first.sent, i.sent]));
      }
    } else {
      final sided = i.side == null || i.side == 'both'
          ? pres
          : pres.where((f) => f.side == i.side || f.side == 'both' || f.side == null);
      final p = sided.where((f) => _denialApplies(i, f)).toList();
      if (p.isNotEmpty) {
        flags.add(_flag('negation', Severity.high, "Findings describe '${p.first.word}' but the impression denies it.",
            [p.first.sent, i.sent]));
      }
    }
  }
  return _dedupe(flags);
}

List<CheckFlag> _checkNormalVsImpression(List<Record> fr, List<Record> ir, Set<String> mentioned) {
  final flags = <CheckFlag>[];
  final normals = fr.where((f) => f.concept == 'normal').toList();
  for (final i in ir) {
    if (!i.present || i.concept == 'normal' || i.organ == null) continue;
    final hit = normals.where((n) => n.organ == i.organ && sidesOk(n.side, i.side)).toList();
    // A described abnormality of the same organ and side in the findings
    // explains the impression.
    final explained =
        fr.any((f) => f.present && f.concept != 'normal' && f.organ == i.organ && sidesOk(f.side, i.side));
    if (hit.isNotEmpty && !explained) {
      flags.add(_flag(
          'normal_vs_impression',
          Severity.high,
          "Findings describe the ${i.organ} as normal, but the impression reports '${i.word}'.",
          [hit.first.sent, i.sent]));
    } else if (!mentioned.contains(i.organ)) {
      flags.add(_flag('normal_vs_impression', Severity.note,
          'The impression mentions the ${i.organ}, which the findings do not describe.', [i.sent]));
    }
  }
  return _dedupe(flags);
}

typedef _Measurement = ({String family, double value, String text});

const _number = r'(\d+(?:\.\d+)?)';

/// (family, unit pattern, factor to the family's base unit: mm, g, ml, %).
final _units = <(String, RegExp, double Function(String))>[
  for (final (family, unit, factor) in <(String, String, double Function(String))>[
    ('length', r'(mm|millimet(?:er|re)s?|cm|centimet(?:er|re)s?)', (u) => u.startsWith('m') ? 1.0 : 10.0),
    ('weight', r'(g|gm|gms|grams?|kg|kilograms?)', (u) => u.startsWith('k') ? 1000.0 : 1.0),
    ('volume', r'(ml|cc|milliliters?|lit(?:er|re)s?)', (u) => u.startsWith('l') ? 1000.0 : 1.0),
    ('percent', r'(%|percent)', (u) => 1.0),
  ])
    (
      family,
      pyRegExp('$_number(?:\\s*(?:x|by|into|×)\\s*$_number)?(?:\\s*(?:x|by|into|×)\\s*$_number)?\\s*$unit(?![a-z])'),
      factor
    ),
];

/// Every number with a unit in [s], in the family's base unit. "3.5 x 1.5 cm"
/// gives two lengths.
List<_Measurement> _allMeasurements(String s) {
  final c = clean(s);
  final out = <_Measurement>[];
  for (final (family, rx, factor) in _units) {
    for (final m in rx.allMatches(c)) {
      for (final g in [m[1], m[2], m[3]]) {
        if (g == null || g.isEmpty) continue;
        final value = double.parse((double.parse(g) * factor(m[4]!)).toStringAsFixed(3));
        out.add((family: family, value: value, text: m[0]!));
      }
    }
  }
  return out;
}

List<CheckFlag> _checkMeasurements(List<String> f, List<String> i) {
  final flags = <CheckFlag>[];
  final fvals = [
    for (final s in f)
      for (final m in _allMeasurements(s)) (m, s),
  ];
  for (final s in i) {
    for (final m in _allMeasurements(s)) {
      final v = m.value;
      final pool = fvals.where((x) => x.$1.family == m.family).toList();
      if (pool.isEmpty || pool.any((x) => (v - x.$1.value).abs() < 0.01)) continue;
      final swap = pool
          .where((x) =>
              m.family == 'length' && ((v - x.$1.value * 10).abs() < 0.01 || (v * 10 - x.$1.value).abs() < 0.01))
          .toList();
      final near = pool.where((x) => x.$1.value != 0 && (v - x.$1.value).abs() / x.$1.value <= 0.10).toList();
      if (swap.isNotEmpty) {
        flags.add(_flag(
            'measurement',
            Severity.high,
            "'${m.text}' in the impression looks like a cm/mm mix-up of '${swap.first.$1.text}' in the findings.",
            [swap.first.$2, s]));
      } else if (near.isNotEmpty) {
        flags.add(_flag(
            'measurement',
            Severity.note,
            "'${m.text}' in the impression is close to but not the same as '${near.first.$1.text}' in the findings.",
            [near.first.$2, s]));
      } else {
        flags.add(_flag('measurement', Severity.medium,
            "'${m.text}' in the impression does not match any value in the findings.", [s]));
      }
    }
  }
  return _dedupe(flags);
}

List<CheckFlag> _checkSex(Reader reader, List<String> sents, String sex) {
  final flags = <CheckFlag>[];
  final wrong = sex == 'female' ? maleOnly : femaleOnly;
  for (final s in sents) {
    final c = clean(s);
    final neg = reader.negRanges(c);
    for (final o in reader.organSpans(c)) {
      if (!wrong.contains(o.name)) continue;
      final negated = neg.any((r) => r.$1 <= o.start && o.start < r.$2);
      flags.add(_flag('sex', negated ? Severity.note : Severity.high,
          "'${o.text}' is mentioned in a report for a $sex patient.", [s]));
    }
  }
  return _dedupe(flags);
}

final _letters = RegExp(r'[a-z]+');

/// "ileum" (bowel) and "ilium" (bone) sound the same when dictated. The words
/// around tell which one is meant.
List<CheckFlag> _checkLookalikes(List<String> sents) {
  final flags = <CheckFlag>[];
  for (final s in sents) {
    final ts = {for (final m in _letters.allMatches(clean(s))) m[0]!};
    final bowel = ts.any(ileumCues.contains), bone = ts.any(iliumCues.contains);
    for (final w in const ['ileum', 'ilium']) {
      if (!ts.contains(w)) continue;
      final want = bowel && !bone ? 'ileum' : (bone && !bowel ? 'ilium' : null);
      if (want != null && want != w) {
        flags.add(_flag(
            'lookalike', Severity.high, "'$w' is written, but the surrounding words suggest '$want'.", [s]));
      } else if (want == null) {
        flags.add(_flag('lookalike', Severity.note,
            "'$w' could not be confirmed from context; please check ileum (bowel) or ilium (bone).", [s]));
      }
    }
  }
  return flags;
}
