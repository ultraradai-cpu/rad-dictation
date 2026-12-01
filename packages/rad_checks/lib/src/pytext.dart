/// Text helpers that behave like the Python the rules were first written in.
///
/// The rules are a port of a Python prototype and are scored against it, so
/// regular expressions and string splitting must agree with Python's `re` and
/// `str` and not with Dart's defaults. The differences that matter:
/// Python's `\w`, `\b` and `\s` know all Unicode letters, digits and spaces;
/// Dart's know ASCII letters only and a slightly different set of spaces.
library;

const _wordIn = r'\p{L}\p{N}_';
const _word = '[$_wordIn]';
const _boundary = '(?:(?<=$_word)(?!$_word)|(?<!$_word)(?=$_word))';

/// The characters Python's `str.isspace` and `\s` accept.
const _spaceIn = r'\t\n\x0b\x0c\r\x1c-\x1f \x85\xa0  -     　';

/// Compiles a pattern written for Python's `re` so that `\b`, `\w` and `\s`
/// mean what they mean there. (`\d` is left as ASCII digits; see the README.)
RegExp pyRegExp(String pattern, {bool ignoreCase = false}) {
  final out = StringBuffer();
  var inClass = false;
  for (var i = 0; i < pattern.length; i++) {
    final ch = pattern[i];
    if (ch == r'\' && i + 1 < pattern.length) {
      final next = pattern[++i];
      if (next == 'b' && !inClass) {
        out.write(_boundary);
      } else if (next == 'w') {
        out.write(inClass ? _wordIn : _word);
      } else if (next == 's') {
        out.write(inClass ? _spaceIn : '[$_spaceIn]');
      } else {
        out
          ..write(r'\')
          ..write(next);
      }
      continue;
    }
    if (ch == '[') inClass = true;
    if (ch == ']') inClass = false;
    out.write(ch);
  }
  return RegExp(out.toString(), unicode: true, caseSensitive: !ignoreCase);
}

final _spaces = pyRegExp(r'\s+');

/// Python's `s.split()`: the words between runs of white space, none empty.
List<String> pyWords(String s) => [
      for (final w in s.split(_spaces))
        if (w.isNotEmpty) w,
    ];

/// Python's `s.strip(chars)`.
String pyStrip(String s, String chars) {
  var a = 0, b = s.length;
  while (a < b && chars.contains(s[a])) {
    a++;
  }
  while (b > a && chars.contains(s[b - 1])) {
    b--;
  }
  return s.substring(a, b);
}

/// Python's `s[a:b]` for non-negative bounds: out-of-range bounds are clipped.
String pySlice(String s, int a, [int? b]) {
  final end = (b ?? s.length).clamp(0, s.length);
  final start = a.clamp(0, end);
  return s.substring(start, end);
}

/// Python's `s.rfind(sub, 0, end)`.
int pyRfind(String s, String sub, int end) => pySlice(s, 0, end).lastIndexOf(sub);

/// Compiles [pattern] so that it must match a whole string, start to end
/// (Python's `re.fullmatch`). Use with `hasMatch`.
RegExp pyFullRegExp(String pattern) => pyRegExp('^(?:$pattern)\$');

/// Python's `s.lower()`. Dart lowers a dotted capital I to a plain "i";
/// Python keeps the dot as a separate combining mark, which then splits the
/// word for `[a-z]+`.
String pyLower(String s) => s.replaceAll('\u0130', 'i\u0307').toLowerCase();

/// Lower case, hyphens to spaces, runs of white space to one space.
String clean(String t) {
  final c = pyLower(t).replaceAll('-', ' ').replaceAll(_spaces, ' ');
  return pyStrip(c, ' ');
}
