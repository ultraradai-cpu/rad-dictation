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

/// Dictation commands. MedASR marks the ones it recognises in braces
/// ("{full stop}", "{comma}", "{query}"); those are always obeyed. The plain
/// words are obeyed only where they cannot be report wording: "colon" is also
/// an organ ("sigmoid colon"), "period" is also a word ("last menstrual
/// period") and "query" also starts a question, so those three plain words
/// are left as written.
const _commands = <String, String>{
  'full stop': '.', 'fullstop': '.', 'period': '.', 'comma': ',', 'colon': ':', 'semicolon': ';', 'semi colon': ';',
  'question mark': '?', 'query': '?', 'open bracket': '(', 'open brackets': '(', 'open parenthesis': '(',
  'close bracket': ')', 'close brackets': ')', 'close parenthesis': ')', 'hyphen': '-', 'dash': '-',
  'next line': '\n', 'new line': '\n', 'next paragraph': '\n\n', 'new paragraph': '\n\n',
};
const _plainCommands = [
  ('full stop', '.'), ('fullstop', '.'), ('comma', ','), ('semicolon', ';'), ('semi colon', ';'), ('question mark', '?'),
  ('open bracket', '('), ('close bracket', ')'), ('next line', '\n'), ('new line', '\n'), ('next paragraph', '\n\n'),
  ('new paragraph', '\n\n'),
];
final _braced = RegExp(r'\{\s*([a-z ]+?)\s*\}', caseSensitive: false);

/// Replaces the dictation commands in [text] with the marks they stand for.
String _applyCommands(String text, void Function() counted) {
  var out = text.replaceAllMapped(_braced, (m) {
    final mark = _commands[m[1]!.toLowerCase().replaceAll(RegExp(r'\s+'), ' ')];
    counted();
    // An unknown command keeps its words, so nothing said is lost.
    return mark == null ? ' ${m[1]} ' : '\u0001$mark\u0001';
  });
  for (final (words, mark) in _plainCommands) {
    out = out.replaceAllMapped(
      RegExp('(?<![A-Za-z])${words.replaceAll(' ', r'[\s,.]+')}(?![A-Za-z])[.,]?', caseSensitive: false),
      (m) {
        counted();
        return '\u0001$mark\u0001';
      },
    );
  }
  // Lay the marks out: no space before . , : ; ? ), none after (, a line break eats the spaces round it.
  out = out
      .replaceAllMapped(RegExp(r'[ \t]*([.,:;?!]?)[ \t]*\u0001([.,:;?\-])\u0001'), (m) => m[1]!.isNotEmpty && '.,;:?'.contains(m[2]!) ? m[2]! : '${m[1]}${m[2]}')
      .replaceAll(RegExp('[ \t]*\u0001\\(\u0001[ \t]*'), ' (')
      .replaceAll(RegExp('[ \t]*\u0001\\)\u0001'), ')')
      .replaceAllMapped(RegExp('[ \t,]*\u0001(\n+)\u0001[ \t]*'), (m) => m[1]!)
      .replaceAll('\u0001', '');
  // "?" said before a word ("query appendicitis") stays in front of it.
  out = out.replaceAllMapped(RegExp(r'(^|[.:\n]\s*)\?\s*(?=[A-Za-z])'), (m) => '${m[1]}?');
  return out;
}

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

  var spoken = 0;
  text = _applyCommands(text, () => spoken++);
  if (spoken > 0) counts['spoken punctuation'] = spoken;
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
  text = text.replaceAllMapped(RegExp(r'[ \t]+([.,:;?)])'), (m) => m[1]!);
  // A mark said where the engine had already put one: keep one ("normal.." -> "normal.").
  text = text.replaceAllMapped(RegExp(r'([.,;:?])[.,;:]+'), (m) => m[1]!);
  text = text.replaceAll(RegExp(r',\.'), '.');
  text = text.replaceAllMapped(RegExp(r'([,;:?])(?=[A-Za-z(])|(\.)(?=[A-Z(])'), (m) => '${m[1] ?? m[2]} ');
  text = text.replaceAll(RegExp(r'[ \t]*\n[ \t]*'), '\n');
  // Capital at the start, after a line break, and after a full stop or question
  // mark that ends a word ("normal. the" -> "normal. The", but not "e.g. a").
  text = text.replaceAllMapped(
    RegExp(r'(^\s*|\n\s*|(?<=(?:[A-Za-z]{2}|[0-9)])[.?]\s+)|(?<=^\?\s*|\n\?\s*))([a-z])'),
    (m) => '${m[1] ?? ''}${m[2]!.toUpperCase()}',
  );

  return FormatResult(
    text.trim(),
    [for (final e in counts.entries) FormatChange(e.key, e.value)],
  );
}
