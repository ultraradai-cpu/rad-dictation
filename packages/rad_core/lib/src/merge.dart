/// Merges what two speech engines heard into one sentence, word by word, and
/// decides which differences the radiologist must look at.
///
/// Neither engine is simply trusted. Where they agree, the words stand. Where
/// they differ:
/// - a difference that touches a side, a number, a unit, a negation or a
///   look-alike word is never settled silently: it is marked [Importance.critical];
/// - if one engine wrote a real word and the other a non-word, the real word
///   wins and nothing is flagged;
/// - if both wrote real words and a medical term is involved, it is marked
///   [Importance.review];
/// - ordinary small-word differences ("is" / "are") are not flagged;
/// - if the word before the difference starts a known medical phrase
///   ("ligamentum ...") and neither engine wrote a word that completes one,
///   it is marked for review even if one side is made of real words. This
///   catches a wrong phrase of ordinary words beating a non-word in silence.
///
/// Hesitation sounds ("uh", "um") are left out of the merged text and counted.
library;

import 'lexicon.dart';
import 'text_compare.dart';

enum Importance { none, review, critical }

enum Chosen { heard, rechecked }

/// One place where the engines differed, and what was done about it.
class MergeDecision {
  const MergeDecision({required this.heard, required this.rechecked, required this.chosen, required this.importance, required this.reason});

  /// The fast engine's words here (may be empty).
  final String heard;

  /// The re-check engine's words here (may be empty).
  final String rechecked;

  /// Whose words went into the merged text.
  final Chosen chosen;
  final Importance importance;

  /// Why, in plain words. Shown to the user next to the flag.
  final String reason;

  @override
  String toString() => '[${importance.name}] "$heard" | "$rechecked" -> ${chosen.name} ($reason)';
}

class MergedSentence {
  const MergedSentence({required this.text, required this.decisions, required this.fillersRemoved});

  final String text;

  /// Every place the engines differed, in order.
  final List<MergeDecision> decisions;

  /// How many hesitation sounds were left out.
  final int fillersRemoved;

  /// The decisions the radiologist must look at.
  List<MergeDecision> get flags => [for (final d in decisions) if (d.importance != Importance.none) d];
  bool get needsReview => flags.isNotEmpty;
  bool get hasCritical => decisions.any((d) => d.importance == Importance.critical);
}

const _fillers = {'uh', 'um', 'er', 'erm', 'eh', 'ah', 'hmm'};
const _negations = {'no', 'not', 'without', 'nor', 'absent', 'negative', 'non', 'never'};
const _units = {'mm', 'cm', 'ml', 'cc', 'millimeter', 'millimeters', 'millimetre', 'millimetres', 'centimeter', 'centimeters', 'centimetre', 'centimetres'};
final _criticalWords = {for (final (a, b) in criticalPairs) ...[a, b]};

const _numberWords = {
  'zero': '0', 'one': '1', 'two': '2', 'three': '3', 'four': '4', 'five': '5', 'six': '6', 'seven': '7',
  'eight': '8', 'nine': '9', 'ten': '10', 'eleven': '11', 'twelve': '12', 'thirteen': '13', 'fourteen': '14',
  'fifteen': '15', 'sixteen': '16', 'seventeen': '17', 'eighteen': '18', 'nineteen': '19', 'twenty': '20',
};
/// British and American spellings, and the two spellings of disc, count as one word.
const _spellings = {
  'disk': 'disc', 'disks': 'discs', 'caecum': 'cecum', 'caecal': 'cecal', 'oedema': 'edema', 'oedematous': 'edematous',
  'oesophagus': 'esophagus', 'oesophageal': 'esophageal', 'haemangioma': 'hemangioma', 'haematoma': 'hematoma',
  'haemorrhage': 'hemorrhage', 'haemorrhagic': 'hemorrhagic', 'anaemia': 'anemia', 'foetal': 'fetal', 'foetus': 'fetus',
  'paediatric': 'pediatric', 'tumour': 'tumor', 'tumours': 'tumors', 'calibre': 'caliber', 'centre': 'center',
  'fibre': 'fiber', 'colour': 'color', 'oestrogen': 'estrogen', 'haemoglobin': 'hemoglobin', 'leucocyte': 'leukocyte',
  'visualised': 'visualized', 'visualise': 'visualize', 'localised': 'localized', 'generalised': 'generalized',
  'characterised': 'characterized', 'organised': 'organized', 'grey': 'gray', 'ischaemia': 'ischemia', 'ischaemic': 'ischemic',
};
/// Ordinal numbers ("eighth rib") compare as numbers, so "eighth" and "8th" are
/// the same and "eighth" and "ninth" differ on a number.
const _ordinals = {
  'first': '1st', 'second': '2nd', 'third': '3rd', 'fourth': '4th', 'fifth': '5th', 'sixth': '6th', 'seventh': '7th',
  'eighth': '8th', 'ninth': '9th', 'tenth': '10th', 'eleventh': '11th', 'twelfth': '12th',
};
const _unitForms = {
  'centimeter': 'cm', 'centimeters': 'cm', 'centimetre': 'cm', 'centimetres': 'cm',
  'millimeter': 'mm', 'millimeters': 'mm', 'millimetre': 'mm', 'millimetres': 'mm',
};

/// The form of a word used for comparing the two engines. Two ways of writing
/// the same thing said ("eight" and "8", "centimeters" and "cm") get one key,
/// so they are not reported as a difference.
String _key(String token) {
  final k = token.toLowerCase().replaceAll(RegExp(r"^[^a-z0-9]+|[^a-z0-9]+$"), '');
  return _numberWords[k] ?? _ordinals[k] ?? _unitForms[k] ?? _spellings[k] ?? k;
}

/// True if [word] is one where a mistake changes the meaning of a report: a
/// side, a number, a unit, a negation or one of a look-alike pair. Such words
/// are always shown to the radiologist and never changed automatically.
bool isCriticalWord(String word) => _isCritical(_key(word));

bool _isCritical(String key) =>
    _criticalWords.contains(key) || _negations.contains(key) || _units.contains(key) || RegExp(r'\d').hasMatch(key);

/// How alike two pieces of text are when written without spaces: 1 is the
/// same letters, 0 is nothing in common. Used as a rough stand-in for "sounds alike".
double _alike(List<String> a, List<String> b) {
  final x = a.join(), y = b.join();
  if (x.isEmpty || y.isEmpty) return 0;
  var prev = List.generate(y.length + 1, (j) => j);
  for (var i = 1; i <= x.length; i++) {
    final cur = List.filled(y.length + 1, i);
    for (var j = 1; j <= y.length; j++) {
      final sub = prev[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1);
      final ins = cur[j - 1] + 1, del = prev[j] + 1;
      cur[j] = sub < ins ? (sub < del ? sub : del) : (ins < del ? ins : del);
    }
    prev = cur;
  }
  final longest = x.length > y.length ? x.length : y.length;
  return 1 - prev[y.length] / longest;
}

/// Small words that are never treated as the second half of a split word:
/// "a typical" stays two words even though "atypical" is a medical term.
const _smallWords = {'a', 'an', 'the', 'is', 'in', 'on', 'of', 'to', 'and', 'or', 'no', 'at', 'as', 'by', 'it', 'be', 'are', 'was', 'with', 'for', 'not'};

/// Joins two neighbouring words when together they make a medical term and
/// apart they do not make sense as two words: "the cal sac" -> "thecal sac",
/// "is chemia" -> "ischemia". A pair is joined only if the joined word is a
/// medical term, is not an everyday word, and one half is not a known word or
/// is a short fragment (three letters or fewer) that is not a common small word.
/// "a typical" is not joined: both halves are ordinary words. A negation is
/// never joined away: "no dular" stays two words, so the "no" is still seen.
List<String> joinSplitWords(List<String> words, Lexicon lexicon) {
  String bare(String t) => t.toLowerCase().replaceAll(RegExp(r"^[^a-z0-9]+|[^a-z0-9]+$"), '');
  final out = <String>[];
  for (var i = 0; i < words.length; i++) {
    if (i + 1 < words.length) {
      final x = bare(words[i]), y = bare(words[i + 1]);
      final joined = x + y;
      // Only join where nothing but letters separates the halves.
      final plain = RegExp(r'^[A-Za-z]+$');
      final first = words[i].replaceAll(RegExp(r'^[^A-Za-z]+'), '');
      if (x.isNotEmpty && y.isNotEmpty && plain.hasMatch(first) && RegExp(r'^[A-Za-z]').hasMatch(words[i + 1]) &&
          lexicon.isMedical(joined) && !lexicon.isOrdinary(joined) && !lexicon.isMedical(x) && !lexicon.isMedical(y) &&
          !_negations.contains(x) && !_negations.contains(y)) {
        bool fragment(String w) => !lexicon.knows(w) || (w.length <= 3 && !_smallWords.contains(w));
        if (fragment(x) || fragment(y)) {
          final lead = words[i].substring(0, words[i].length - first.length);
          out.add('$lead$first${words[i + 1].substring(words[i + 1].indexOf(RegExp(r'[A-Za-z]')))}');
          i++;
          continue;
        }
      }
    }
    out.add(words[i]);
  }
  return out;
}

/// Two wordings count as sounding alike at or above this value.
const _soundsAlike = 0.5;

/// The numbers, negations and look-alike words in [w], in order. Two
/// wordings with the same letters can still differ in these: "1.5" and "15",
/// "2 3" and "23", "no dular" and "nodular".
List<String> _meaningWords(List<String> w) => [
      for (final m in RegExp(r'\d+(?:\.\d+)?').allMatches(w.join(' '))) m[0]!,
      for (final t in w)
        if (_negations.contains(t) || _criticalWords.contains(t) || _units.contains(t)) t,
    ];

bool _sameMeaningWords(List<String> wa, List<String> wb) {
  final x = _meaningWords(wa), y = _meaningWords(wb);
  if (x.length != y.length) return false;
  for (var i = 0; i < x.length; i++) {
    if (x[i] != y[i]) return false;
  }
  return true;
}

/// For each look-alike word, every word it can be mistaken for.
final Map<String, List<String>> _partner = () {
  final m = <String, List<String>>{};
  for (final (a, b) in criticalPairs) {
    m.putIfAbsent(a, () => []).add(b);
    m.putIfAbsent(b, () => []).add(a);
  }
  return m;
}();

/// True when [wa] is a garbled spelling of [wb] rather than a different
/// critical word: the re-check wrote real words, the other engine wrote at
/// least one non-word, the difference contains no number, unit or negation,
/// and [wa] is clearly closer to [wb] than to [wb] with its look-alike word
/// swapped for the other of the pair ("hyperhatoic" is closer to
/// "hyperechoic" than to "hypoechoic"; "distaluretic" is closer to "distal
/// ureteric" than to "proximal ureteric"). When this cannot be told, the
/// difference stays critical.
bool _garbledSame(List<String> wa, List<String> wb, Lexicon lexicon) {
  if (wa.isEmpty || wb.isEmpty) return false;
  if (!wb.every(lexicon.knows) || wa.expand((t) => t.split('-')).every(lexicon.knows)) return false;
  for (final w in [...wa, ...wb]) {
    if (RegExp(r'\d').hasMatch(w) || _negations.contains(w) || _units.contains(w)) return false;
  }
  if (wa.any(_criticalWords.contains)) return false; // the other engine wrote a real look-alike word itself
  if (!wb.any(_partner.containsKey)) return false;
  // Look-alike pairs often share an ending ("hyper|echoic", "hypo|echoic"): what
  // tells them apart is the start. If the garbled word starts like the kept
  // word and not like its pair, it is the same word.
  for (final w in wb) {
    final partners = _partner[w];
    if (partners == null) continue;
    // The other engine must have written something that resembles this very
    // word. If it left the word out ("the renalpelvis" for "the right renal
    // pelvis"), only one engine heard it, and that stays critical.
    var best = '';
    var bestScore = 0.0;
    for (final t in [...wa, for (final x in wa) ...x.split('-')]) {
      final sc = _alike([t], [w]);
      if (sc > bestScore) {
        bestScore = sc;
        best = t;
      }
    }
    if (bestScore < 0.5) return false;
    // Look-alike words often share an ending ("hyper|echoic", "hypo|echoic"):
    // what tells them apart is the start. The garbled word must start like the
    // kept word and not like any word it can be mistaken for, or, failing that,
    // be clearly closer to it than to each of them.
    for (final q in partners) {
      var shared = 0;
      while (shared < w.length && shared < q.length && w[w.length - 1 - shared] == q[q.length - 1 - shared]) {
        shared++;
      }
      final mine = w.substring(0, w.length - shared), theirs = q.substring(0, q.length - shared);
      if (theirs.length >= 3 && wa.any((t) => t.startsWith(theirs))) return false;
      final supports = mine.length >= 3 && best.startsWith(mine);
      if (!supports && _alike([best], [w]) < _alike([best], [q]) + 0.1) return false;
    }
  }
  return true;
}

/// Merges [heard] (fast engine) with [rechecked] (stronger engine).
MergedSentence mergeTranscripts(String heard, String rechecked, Lexicon lexicon) {
  var fillers = 0;
  List<String> tokens(String text) {
    final out = <String>[];
    // "C5C6" and "C5, C6" are the same thing said; split run-together levels before comparing.
    // So are "C4-C5" and "C4, C5", and "x8" and "x 8".
    final spaced = text
        .replaceAllMapped(RegExp(r'(\d)(?=[A-Za-z]\d)'), (m) => '${m[1]} ')
        .replaceAllMapped(RegExp(r'\b([A-Za-z]\d{1,2})-(?=[A-Za-z]\d)'), (m) => '${m[1]} ')
        .replaceAllMapped(RegExp(r'\b[xX](?=\d)'), (m) => 'x ')
        .replaceAll(RegExp(r'\ba prox\b', caseSensitive: false), 'approx')
        // "9mm" and "9 mm", "18 by 14" and "18 x 14", "centre meters" and "centimeters".
        .replaceAllMapped(RegExp(r'(\d)(mm|cm|ml|cc)\b', caseSensitive: false), (m) => '${m[1]} ${m[2]}')
        .replaceAllMapped(RegExp(r'(\d)\s+by\s+(?=\d)', caseSensitive: false), (m) => '${m[1]} x ')
        .replaceAll(RegExp(r'\b(centre|centi|center)\s+met(er|re)s\b', caseSensitive: false), 'centimeters')
        // "cm/sec", "cm/s" and "centimeters per second" are the same.
        .replaceAllMapped(RegExp(r'\b(cm|mm|m)\s*/\s*\.?\s*(sec|second|s)\b', caseSensitive: false), (m) => '${m[1]} per second')
        .replaceAll(RegExp(r'\bper\s+sec\b', caseSensitive: false), 'per second')
        // "3-millimeter" and "3 mm", "four-millimeter" and "4 mm".
        .replaceAllMapped(RegExp(r'\b(\w+)-(mm|cm|millimet\w*|centimet\w*)\b', caseSensitive: false), (m) => '${m[1]} ${m[2]}');
    for (final t in joinSplitWords(spaced.split(RegExp(r'\s+')), lexicon)) {
      final k = _key(t);
      if (k.isEmpty) continue;
      if (_fillers.contains(k)) {
        fillers++;
        continue;
      }
      out.add(t);
    }
    return out;
  }

  final a = tokens(heard), b = tokens(rechecked);
  fillers = (fillers + 1) ~/ 2; // counted once per engine; report roughly one per sound
  final ka = [for (final t in a) _key(t)], kb = [for (final t in b) _key(t)];

  final lcs = List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0));
  for (var i = a.length - 1; i >= 0; i--) {
    for (var j = b.length - 1; j >= 0; j--) {
      lcs[i][j] = ka[i] == kb[j] ? lcs[i + 1][j + 1] + 1 : (lcs[i + 1][j] >= lcs[i][j + 1] ? lcs[i + 1][j] : lcs[i][j + 1]);
    }
  }

  final out = <String>[];
  final decisions = <MergeDecision>[];
  final ra = <int>[], rb = <int>[];

  void settle() {
    if (ra.isEmpty && rb.isEmpty) return;
    final wa = [for (final i in ra) ka[i]], wb = [for (final j in rb) kb[j]];
    final ta = [for (final i in ra) a[i]].join(' '), tb = [for (final j in rb) b[j]].join(' ');
    bool allKnown(List<String> w) => w.isNotEmpty && w.every(lexicon.knows);
    bool anyMedical(List<String> w) => w.any(lexicon.isMedical);
    // The word before this difference, if it starts a known phrase ("ligamentum" -> flavum, nuchae...).
    final head = out.isEmpty ? '' : _key(out.last);
    final next = lexicon.isOrdinary(head) ? const <String>{} : lexicon.continuations(head);
    bool completesPhrase(List<String> w) => w.isNotEmpty && next.contains(w.first);
    final alike = _alike(wa, wb) >= _soundsAlike;
    final Chosen chosen;
    final Importance importance;
    final String reason;
    String letters(List<String> w) => w.join().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (letters(wa) == letters(wb) && _sameMeaningWords(wa, wb)) {
      // Written differently, said the same: "echo texture" / "echotexture", "T-I-R-A-DS3" / "TIRADS 3".
      chosen = Chosen.rechecked;
      importance = Importance.none;
      reason = 'the same words written differently';
    } else if ([...wa, ...wb].any(_isCritical) && _garbledSame(wa, wb, lexicon)) {
      chosen = Chosen.rechecked;
      importance = Importance.none;
      reason = 'the other engine wrote a garbled form of the same word';
    } else if ([...wa, ...wb].any(_isCritical)) {
      // Flagged either way; where the re-check wrote a non-word and the other
      // engine real words, the real words are shown.
      chosen = allKnown(wa) && !allKnown(wb) ? Chosen.heard : Chosen.rechecked;
      importance = Importance.critical;
      reason = 'the engines differ on a side, number, unit, negation or look-alike word';
    } else if (allKnown(wb) && !allKnown(wa)) {
      chosen = Chosen.rechecked;
      importance = Importance.none;
      reason = 'the fast engine wrote a non-word';
    } else if (allKnown(wa) && !allKnown(wb)) {
      chosen = Chosen.heard;
      importance = Importance.none;
      reason = 're-check engine wrote a non-word';
    } else if (allKnown(wb) && completesPhrase(wb) && !completesPhrase(wa)) {
      chosen = Chosen.rechecked;
      importance = Importance.none;
      reason = 'the re-check engine completed the known phrase "$head ${wb.first}"';
    } else if (allKnown(wa) && completesPhrase(wa) && !completesPhrase(wb)) {
      chosen = Chosen.heard;
      importance = Importance.none;
      reason = 'the fast engine completed the known phrase "$head ${wa.first}"';
    } else if (alike && allKnown(wa) && allKnown(wb) && anyMedical(wb) && !anyMedical(wa)) {
      chosen = Chosen.rechecked;
      importance = Importance.none;
      reason = 'the fast engine wrote an everyday word that sounds like the medical term';
    } else if (alike && allKnown(wa) && allKnown(wb) && anyMedical(wa) && !anyMedical(wb)) {
      chosen = Chosen.heard;
      importance = Importance.none;
      reason = 'the re-check engine wrote an everyday word that sounds like the medical term';
    } else if (!allKnown(wa) && !allKnown(wb)) {
      chosen = Chosen.rechecked;
      importance = Importance.review;
      reason = 'neither engine produced a known word';
    } else if ([...wa, ...wb].any(lexicon.isMedical)) {
      chosen = Chosen.rechecked;
      importance = Importance.review;
      reason = 'the engines wrote different medical terms';
    } else {
      chosen = Chosen.rechecked;
      importance = Importance.none;
      reason = 'ordinary wording difference';
    }
    // A phrase head such as "ligamentum" expects one of a few next words.
    var level = importance;
    var why = reason;
    final before = out.isEmpty ? '' : _key(out.last);
    // Only for heads that are not everyday words: "ligamentum" expects a few
    // endings, while "cervical" or "severe" can be followed by almost anything.
    final expected = lexicon.isOrdinary(before) ? const <String>{} : lexicon.continuations(before);
    // Not after a number or level ("2", "C5"), and not when the kept words are all medical terms.
    final keptWords = chosen == Chosen.heard ? wa : wb;
    final keptMedical = keptWords.isNotEmpty && keptWords.every(lexicon.isMedical);
    if (level == Importance.none && expected.isNotEmpty && !RegExp(r'\d').hasMatch(before) && !keptMedical) {
      bool completes(List<String> w) => w.isNotEmpty && expected.contains(w.first);
      if (!completes(wa) && !completes(wb)) {
        level = Importance.review;
        why = '"$before" is normally followed by ${(expected.toList()..sort()).take(4).join(', ')}; neither engine wrote that';
      }
    }
    out.addAll(chosen == Chosen.heard ? [for (final i in ra) a[i]] : [for (final j in rb) b[j]]);
    decisions.add(MergeDecision(heard: ta, rechecked: tb, chosen: chosen, importance: level, reason: why));
    ra.clear();
    rb.clear();
  }

  var i = 0, j = 0;
  while (i < a.length || j < b.length) {
    if (i < a.length && j < b.length && ka[i] == kb[j]) {
      settle();
      out.add(b[j]); // the re-check engine usually has the better casing and punctuation
      i++;
      j++;
    } else if (j < b.length && (i == a.length || lcs[i][j + 1] >= lcs[i + 1][j])) {
      rb.add(j++);
    } else {
      ra.add(i++);
    }
  }
  settle();
  return MergedSentence(text: out.join(' '), decisions: decisions, fillersRemoved: fillers);
}
