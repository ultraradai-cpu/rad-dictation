/// Tidies dictated radiology text without changing its meaning.
///
/// Rules only; no language model. Every change is reported in
/// [FormatResult.changes] so the app can show what was altered. Nothing is
/// deleted from a dictation: a spoken self-correction is marked, not removed.
library;

/// One kind of change the formatter made, and how many times.
class FormatChange {
  const FormatChange(this.rule, this.count);

  /// Short name of the rule, e.g. `unit to cm`.
  final String rule;

  /// Number of places the rule fired.
  final int count;

  @override
  String toString() => '$rule x$count';
}

class FormatResult {
  const FormatResult(this.text, this.changes);

  final String text;
  final List<FormatChange> changes;
}

/// Marker inserted where the speaker said "sorry" to correct themselves.
const selfCorrectionMarker = '[self-correction?]';

final _spokenPunctuation = <(RegExp, String)>[
  (RegExp(r'\s*\b(full stop|period)\b\s*', caseSensitive: false), '. '),
  (RegExp(r'\s*\bcomma\b\s*', caseSensitive: false), ', '),
  (RegExp(r'\s*\bcolon\b\s*', caseSensitive: false), ': '),
  (RegExp(r'\s*\b(new|next) (line|paragraph)\b\s*', caseSensitive: false), '\n'),
];

// "approx", and the ways speech models mis-hear it, when a number follows.
final _approx = RegExp(r'\b(?:a ?prox|approach|approx)\b\.?(?=\s*\d)', caseSensitive: false);

// "3.5 into 1.5" / "3.5 by 1.5" -> "3.5 x 1.5"
final _dimension = RegExp(r'(\d+(?:\.\d+)?)\s*(?:into|by|×)\s*(?=\d)', caseSensitive: false);

final _centimetre = RegExp(r'(\d)\s*centimet(?:er|re)s?\b', caseSensitive: false);
final _millimetre = RegExp(r'(\d)\s*millimet(?:er|re)s?\b', caseSensitive: false);

// "C4 C5" -> "C4-C5", only for neighbouring levels of the same region.
final _level = RegExp(r'\b([CTLS])\s?(\d{1,2})[\s,]+([CTLS])\s?(\d{1,2})\b', caseSensitive: false);

final _sorry = RegExp(r'\b(?:sorry[, ]+)+', caseSensitive: false);

/// Formats one piece of dictated text.
FormatResult formatDictation(String input) {
  var text = input;
  final counts = <String, int>{};

  void apply(RegExp pattern, String Function(Match) replace, String rule) {
    var n = 0;
    text = text.replaceAllMapped(pattern, (m) {
      final out = replace(m);
      if (out != m[0]) n++;
      return out;
    });
    if (n > 0) counts[rule] = (counts[rule] ?? 0) + n;
  }

  for (final (pattern, replacement) in _spokenPunctuation) {
    apply(pattern, (_) => replacement, 'spoken punctuation');
  }
  apply(_approx, (_) => 'approx.', 'approx');
  apply(_dimension, (m) => '${m[1]} x ', "measurement 'into/by' to x");
  apply(_centimetre, (m) => '${m[1]} cm', 'unit to cm');
  apply(_millimetre, (m) => '${m[1]} mm', 'unit to mm');
  apply(_level, (m) {
    final sameRegion = m[1]!.toUpperCase() == m[3]!.toUpperCase();
    final adjacent = int.parse(m[4]!) == int.parse(m[2]!) + 1;
    if (!sameRegion || !adjacent) return m[0]!;
    final region = m[1]!.toUpperCase();
    return '$region${m[2]}-$region${m[4]}';
  }, 'vertebral level');
  apply(_sorry, (_) => '$selfCorrectionMarker ', 'self-correction marked, nothing removed');

  // Whitespace and capitals. These are not reported as changes.
  text = text.replaceAll(RegExp(r'[ \t]+'), ' ');
  text = text.replaceAllMapped(RegExp(r'\s+([.,:])'), (m) => m[1]!);
  text = text.replaceAllMapped(
    RegExp(r'(^|[.\n]\s*)([a-z])'),
    (m) => '${m[1]}${m[2]!.toUpperCase()}',
  );

  return FormatResult(
    text.trim(),
    [for (final e in counts.entries) FormatChange(e.key, e.value)],
  );
}
