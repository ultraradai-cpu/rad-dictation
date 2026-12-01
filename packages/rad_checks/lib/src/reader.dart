/// Reads report text into sentences, and each sentence into records: organ,
/// side, finding, present or absent, qualifiers.
library;

import 'patterns.dart';
import 'pytext.dart';
import 'vocabulary.dart';

/// One finding word in one sentence, or an organ described as normal
/// (`concept == 'normal'`).
class Record {
  Record({
    required this.organ,
    required this.side,
    required this.concept,
    required this.present,
    required this.quals,
    required this.sent,
    required this.word,
  });

  final String? organ;

  /// `left`, `right`, `both` or unknown.
  final String? side;
  final String concept;

  /// False when the sentence denies the finding.
  final bool present;
  final Set<String> quals;

  /// The sentence as written, for the flag's evidence.
  final String sent;
  final String word;
}

/// An organ word in a sentence with the side attached to it.
typedef _Organ = ({int start, int end, String name, String? side});

typedef Reading = ({List<Record> records, Set<String> mentioned, Map<String, Map<String, String>> organSides});

/// The findings text and the impression text. The impression starts at the
/// last "impression(s)" heading word.
(String, String) splitSections(String text) {
  final m = _impression.allMatches(text).toList();
  if (m.isEmpty) return (text, '');
  return (text.substring(0, m.last.start), text.substring(m.last.end));
}

final _impression = pyRegExp(r'\bimpressions?\b\s*(?:are|is|:)?', ignoreCase: true);

// A full stop, but not a decimal point.
final _sentenceEnd = pyRegExp(r'(?<!\d)\.(?!\d)|\.(?=\s|$)|[;\n]+');
final _statementStart = pyRegExp(r'\b(?:there is|there are|no evidence|rest of|visuali[sz]ed)\b');
final _sideBefore = pyRegExp(r'\b(left|right|bilateral|both)\b(?: sided| side)?');
final _sideAfter =
    pyRegExp(r'\b(?:on|in|along|of) the (left|right)\b|\bon (?:either|both) sides?\b|\bbilaterally\b');
final _leftRight = pyRegExp(r'\b(left|right)\b');
final _bothWord = pyRegExp(r'\b(bilateral|bilaterally|both)\b');
final _sideWord = pyRegExp(r'\b(left|right|bilateral|both)\b');
final _listGap = pyFullRegExp(r'\s*(?:,|or|nor|and|/)?\s*(?:(?:,|or|nor|and)\s+)?(?:[a-z]+\s+){0,6}');
final _listJoin = pyRegExp(r',|\bor\b|\bnor\b|\band\b|/');
final _organList = pyFullRegExp(r'[\s,]*(?:and|or|both|the|left|right|bilateral)?[\s,]*(?:and|the|both|left|right)?\s*');
final _token = RegExp(r'[a-z0-9]+');

bool sidesOk(String? a, String? b) => a == b || a == null || a == 'both' || b == null || b == 'both';

/// Reads text with the hand-written lists first and [vocabulary] for what
/// they do not cover.
class Reader {
  Reader(this.vocabulary);

  final CheckVocabulary vocabulary;

  /// Organ words in the cleaned sentence [c], in text order.
  List<Span> organSpans(String c) {
    final out = handSpans(organPatterns, c);
    if (vocabulary.isEmpty) return out;
    bool free(int a, int b) => !out.any((t) => t.start < b && a < t.end);
    for (final (a, b, organ, text) in _lexiconHits(c, vocabulary.anatomy)) {
      if (free(a, b)) out.add((start: a, end: b, name: organ, text: text));
    }
    // A finding that names its own organ.
    for (final (a, b, f, text) in _lexiconHits(c, vocabulary.findings)) {
      final site = f.site;
      if (site != null && free(a, b)) out.add((start: a, end: b, name: site, text: text));
    }
    return out..sort((a, b) => a.start.compareTo(b.start));
  }

  /// Finding words in the cleaned sentence [c], in text order.
  List<Span> conceptSpans(String c) {
    final out = handSpans(conceptPatterns, c);
    if (vocabulary.isEmpty) return out;
    bool free(int a, int b) => !out.any((t) => t.start < b && a < t.end);
    for (final (a, b, f, text) in _lexiconHits(c, vocabulary.findings)) {
      if (free(a, b)) out.add((start: a, end: b, name: f.concept, text: text));
    }
    return out..sort((a, b) => a.start.compareTo(b.start));
  }

  /// Vocabulary terms in [c], longest first (up to four words), also trying
  /// the last word without a final "s".
  static List<(int, int, T, String)> _lexiconHits<T>(String c, Map<String, T> table) {
    final toks = _token.allMatches(c).toList();
    final out = <(int, int, T, String)>[];
    var i = 0;
    while (i < toks.length) {
      var used = 0;
      for (var n = 4; n >= 1 && used == 0; n--) {
        if (i + n > toks.length) continue;
        final words = [for (final t in toks.sublist(i, i + n)) t[0]!];
        final phrase = words.join(' ');
        final last = words.last;
        final singular = last.endsWith('s')
            ? [...words.take(n - 1), last.substring(0, last.length - 1)].join(' ')
            : '';
        for (final cand in [phrase, singular]) {
          if (cand.isEmpty) continue;
          final value = table[cand];
          if (value != null) {
            out.add((toks[i].start, toks[i + n - 1].end, value, phrase));
            used = n;
            break;
          }
        }
      }
      i += used == 0 ? 1 : used;
    }
    return out;
  }

  List<String> sentences(String text) {
    final parts = text.split(_sentenceEnd);
    final words = pyWords(text).length;
    final stops = parts.length - 1;
    // Hardly any full stops: fast unpunctuated dictation.
    final runOn = words > 30 && stops <= words / 60;
    final out = <String>[];
    for (final part in parts) {
      final p = pyStrip(part, ' ,:');
      if (!runOn) {
        out.add(p);
        continue;
      }
      var last = 0;
      final pieces = <String>[];
      for (final k in _runOnCuts(p)) {
        pieces.add(pySlice(p, last, k));
        last = k;
      }
      pieces.add(pySlice(p, last));
      out.addAll(pieces.map((x) => pyStrip(x, ' ,')));
    }
    return [
      for (final s in out)
        if (s.isNotEmpty) s,
    ];
  }

  /// Where a new statement starts in unpunctuated dictation: before "there
  /// is", "no evidence", "rest of", and before an organ that is the subject
  /// of a verb ("spleen is", "both kidneys are", "left ovary shows").
  List<int> _runOnCuts(String p) {
    final c = pyLower(p);
    final cuts = <int>{};
    for (final m in _statementStart.allMatches(c)) {
      if (m.start > 0) cuts.add(m.start);
    }
    for (final o in organSpans(c)) {
      final next = pyWords(pySlice(c, o.end, o.end + 40)).take(3);
      if (!next.any(const {'is', 'are', 'shows', 'show', 'appears', 'appear', 'measures'}.contains)) continue;
      var start = o.start;
      final pre = pyWords(c.substring(0, o.start));
      while (pre.isNotEmpty && const {'the', 'left', 'right', 'both', 'bilateral'}.contains(pre.last)) {
        start = pyRfind(c, pre.removeLast(), start);
      }
      // "no pleural effusion is seen" stays whole.
      final lastTwo = pre.length > 2 ? pre.sublist(pre.length - 2) : pre;
      if (lastTwo.any(const {'no', 'without', 'not', 'nor'}.contains)) continue;
      if (pre.isNotEmpty &&
          const {'of', 'in', 'and', 'or', 'with', 'a', 'an', 'to', 'at', 'involving'}.contains(pre.last)) {
        continue;
      }
      if (start > 0) cuts.add(start);
    }
    return cuts.toList()..sort();
  }

  /// Character ranges of [c] that are denied. A cue covers the first finding
  /// word after it, plus further findings joined by a comma, "or", "nor" or
  /// "and" ("no mass, cyst or calculus"). This keeps run-on dictation from
  /// being negated wholesale.
  List<(int, int)> negRanges(String c) {
    final out = <(int, int)>[];
    final cons = conceptSpans(c);
    for (final m in negCue.allMatches(c)) {
      final after = [
        for (final x in cons)
          if (x.start >= m.end) x,
      ];
      if (after.isEmpty || pyWords(c.substring(m.end, after.first.start)).length > 8) {
        out.add((m.start, m.end + pyWords(c.substring(m.end)).take(6).join(' ').length + 1));
        continue;
      }
      var end = after.first.end;
      for (final x in after.skip(1)) {
        final gap = c.substring(end, x.start);
        if (_listGap.hasMatch(gap) && _listJoin.hasMatch(gap) && !verb.hasMatch(gap)) {
          end = x.end;
        } else {
          break;
        }
      }
      out.add((m.start, end));
    }
    for (final m in negAfter.allMatches(c)) {
      var start = [pyRfind(c, ',', m.start), pyRfind(c, ' and ', m.start), 0].reduce((a, b) => a > b ? a : b);
      final prev = [
        for (final x in organSpans(c))
          if (x.start < m.start) x,
      ];
      // Run-on: reach back to the nearest organ only.
      if (pyWords(c.substring(start, m.start)).length > 10 && prev.isNotEmpty) start = prev.last.start;
      out.add((start, m.end));
    }
    return out;
  }

  /// The side attached to the word at [pos] in [c]: "left kidney", "left
  /// sided effusion", "on the right".
  String? _sideAt(String c, int pos) {
    final before = c.substring(pos - 45 < 0 ? 0 : pos - 45, pos);
    final m = _sideBefore.allMatches(before).toList();
    if (m.isNotEmpty) {
      final rest = before.substring(m.last.end);
      if (pyWords(rest).length <= 3 && !rest.contains(',')) {
        final g = m.last[1]!;
        return g == 'bilateral' || g == 'both' ? 'both' : g;
      }
    }
    final after = pySlice(c, pos, pos + 60);
    final m2 = _sideAfter.firstMatch(after);
    if (m2 != null && !after.substring(0, m2.start).contains(',')) return m2[1] ?? 'both';
    return null;
  }

  /// One record per finding word, plus a `normal` record per organ described
  /// as normal. Also which organs were mentioned at all, and for each organ
  /// the sides it was mentioned on (side -> sentence).
  Reading readRecords(List<String> sents) {
    final recs = <Record>[];
    final mentioned = <String>{};
    final organSides = <String, Map<String, String>>{};
    (String, String?)? carry;
    for (final s in sents) {
      final c = clean(s);
      var organs = <_Organ>[
        for (final o in organSpans(c)) (start: o.start, end: o.end, name: o.name, side: _sideAt(c, o.start)),
      ];
      final concepts = conceptSpans(c);
      final neg = negRanges(c);
      final sides = {for (final m in _leftRight.allMatches(c)) m[1]!};
      final both = _bothWord.hasMatch(c);
      final sole = both && sides.isEmpty ? 'both' : (sides.length == 1 && !both ? sides.first : null);
      final sideWords = [
        for (final m in _sideWord.allMatches(c)) (m.start, m[1] == 'bilateral' || m[1] == 'both' ? 'both' : m[1]!),
      ];
      // A sentence with no organ word carries on about the previous organ.
      if (organs.isEmpty && carry != null) organs = [(start: 0, end: 0, name: carry.$1, side: carry.$2)];
      for (final o in organs) {
        mentioned.add(o.name);
        if (o.side != null) (organSides[o.name] ??= {})[o.side!] = s;
      }
      for (final con in concepts) {
        final a = con.start, b = con.end;
        _Organ? org;
        if (organs.isNotEmpty) {
          final prev = organs.where((x) => x.start <= a).toList();
          final next = organs.where((x) => x.start > a).toList();
          org = prev.isNotEmpty && a - prev.last.end < 90
              ? prev.last
              : (next.isNotEmpty ? next.first : (prev.isNotEmpty ? prev.last : null));
        }
        // A finding word that itself names the organ (pancreatitis,
        // cardiomegaly) binds to that organ.
        final own = organs.where((x) => (x.start <= a && a < x.end) || (a <= x.start && x.start < b));
        if (own.isNotEmpty) org = own.first;
        final before = sideWords.where((sw) => sw.$1 < a);
        final side = org?.side ?? _sideAt(c, a) ?? (before.isNotEmpty ? before.last.$2 : null) ?? sole;
        var prevEnd = 0;
        for (final x in concepts) {
          if (x.end <= a && x.end > prevEnd) prevEnd = x.end;
        }
        // The few words just before this finding.
        final nearWords = pyWords(c.substring(prevEnd, a));
        final near = nearWords.skip(nearWords.length > 5 ? nearWords.length - 5 : 0).join(' ');
        recs.add(Record(
          organ: org?.name,
          side: side,
          concept: con.name,
          present: !neg.any((r) => r.$1 <= a && a < r.$2),
          quals: {
            for (final (q, rx) in qualifiers)
              if (rx.hasMatch(near)) q,
          },
          sent: s,
          word: con.text,
        ));
      }
      final status = List<bool?>.filled(organs.length, null);
      for (var k = organs.length - 1; k >= 0; k--) {
        final o = organs[k];
        final end = k + 1 < organs.length ? organs[k + 1].start : c.length;
        final win = c.substring(o.end, end);
        final nm = normal.firstMatch(win);
        if (nm != null) {
          status[k] = !contrastAfterNormal.hasMatch(win.substring(nm.end)) &&
              !neg.any((r) => r.$1 <= o.end + nm.start && o.end + nm.start < r.$2);
        } else if (k + 1 < organs.length && _organList.hasMatch(win)) {
          status[k] = status[k + 1]; // list: "liver, pancreas and spleen are normal"
        }
        if (status[k] == true &&
            !recs.any((r) => r.sent == s && r.organ == o.name && r.present && sidesOk(r.side, o.side))) {
          recs.add(Record(
            organ: o.name,
            side: o.side ?? (organs.length == 1 ? sole : null),
            concept: 'normal',
            present: true,
            quals: {},
            sent: s,
            word: 'normal',
          ));
        }
      }
      if (organs.isNotEmpty) carry = (organs.first.name, organs.first.side);
    }
    return (records: recs, mentioned: mentioned, organSides: organSides);
  }
}
