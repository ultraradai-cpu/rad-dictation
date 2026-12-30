/// Compares what two speech models heard, word by word, and finds the words
/// that must always be double-checked.
library;

/// A place where the fast model and the re-check model wrote different words.
class Difference {
  const Difference(this.live, this.recheck);

  /// What the fast model wrote here (may be empty).
  final String live;

  /// What the re-check model wrote here (may be empty).
  final String recheck;

  @override
  String toString() => '"$live" -> "$recheck"';
}

/// Word pairs where a swap changes the meaning. A word from this list is
/// highlighted whatever the models say; neither model can be trusted on them.
const criticalPairs = <(String, String)>[
  ('hypoechoic', 'hyperechoic'),
  ('hypodense', 'hyperdense'),
  ('hypointense', 'hyperintense'),
  ('ileum', 'ilium'),
  ('anteverted', 'retroverted'),
  ('hepatopetal', 'hepatofugal'),
  ('left', 'right'),
  ('anterior', 'posterior'),
  ('medial', 'lateral'),
  ('proximal', 'distal'),
  ('benign', 'malignant'),
  ('increased', 'decreased'),
  ('ureter', 'urethra'),
  ('effusion', 'perfusion'),
  ('bilateral', 'unilateral'),
  // Echo and signal types: any one for another changes the finding.
  ('isoechoic', 'hypoechoic'),
  ('isoechoic', 'hyperechoic'),
  ('anechoic', 'hypoechoic'),
  ('anechoic', 'hyperechoic'),
  ('isointense', 'hypointense'),
  ('isointense', 'hyperintense'),
  ('direct', 'indirect'),
];

final _critical = {for (final (a, b) in criticalPairs) ...[a, b]};

List<String> _words(String text) => [
      for (final m in RegExp(r"[a-z0-9]+(?:\.[0-9]+)?").allMatches(text.toLowerCase())) m[0]!,
    ];

/// Hesitation sounds. One engine writing "uh" where the other writes nothing
/// is not a disagreement worth a flag. ("mm" is not here: it is a unit.)
const _fillers = {'uh', 'um', 'er', 'erm', 'eh', 'ah', 'hmm'};

List<String> _contentWords(String text) => [for (final w in _words(text)) if (!_fillers.contains(w)) w];

const _noise = {..._fillers, 'oh', 'ugh', 'huh', 'mm', 'mhm', 'mmhmm', 'ha'};

/// False when [text] is empty or holds nothing but hesitation sounds, which is
/// what a speech engine tends to write for a cough, a click or room noise.
bool hasSpokenContent(String text) => _words(text).any((w) => !_noise.contains(w));

/// The critical words in [text], in order, with repeats.
List<String> criticalWordsIn(String text) => [for (final w in _words(text)) if (_critical.contains(w)) w];

/// Where [live] and [recheck] differ, ignoring case, punctuation and hesitation
/// sounds such as "uh".
/// An empty list means the two models agree.
List<Difference> diffWords(String live, String recheck) {
  final a = _contentWords(live), b = _contentWords(recheck);
  // Longest common subsequence table.
  final t = List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0));
  for (var i = a.length - 1; i >= 0; i--) {
    for (var j = b.length - 1; j >= 0; j--) {
      t[i][j] = a[i] == b[j] ? t[i + 1][j + 1] + 1 : (t[i + 1][j] >= t[i][j + 1] ? t[i + 1][j] : t[i][j + 1]);
    }
  }
  final out = <Difference>[];
  final la = <String>[], lb = <String>[];
  void close() {
    if (la.isNotEmpty || lb.isNotEmpty) out.add(Difference(la.join(' '), lb.join(' ')));
    la.clear();
    lb.clear();
  }

  var i = 0, j = 0;
  while (i < a.length || j < b.length) {
    if (i < a.length && j < b.length && a[i] == b[j]) {
      close();
      i++;
      j++;
    } else if (j < b.length && (i == a.length || t[i][j + 1] >= t[i + 1][j])) {
      lb.add(b[j++]);
    } else {
      la.add(a[i++]);
    }
  }
  close();
  return out;
}
