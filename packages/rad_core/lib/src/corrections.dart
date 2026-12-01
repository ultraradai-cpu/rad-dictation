/// Corrections the radiologist asked the app to remember: "when the engines
/// write X, I mean Y". Applied to dictated text before it reaches the report.
///
/// Safety rules:
/// - A correction is only remembered when the user says so.
/// - A correction that involves a side, number, unit, negation or look-alike
///   word is refused. A remembered rule that turns "left" into "right" could
///   put a wrong side into a report without anyone noticing.
/// - Every use of a correction is reported, so the app can mark the word.
///
/// Stored like the personal word list: an append-only, optionally encrypted
/// journal.
library;

import 'dart:convert';
import 'dart:io';

import 'journal.dart';
import 'merge.dart';

class Correction {
  const Correction(this.from, this.to);

  /// What the engines write, in lower case.
  final String from;

  /// What the user means, as it should be written.
  final String to;

  @override
  bool operator ==(Object other) => other is Correction && other.from == from && other.to == to;
  @override
  int get hashCode => Object.hash(from, to);
  @override
  String toString() => '"$from" -> "$to"';
}

/// Thrown when a correction may not be remembered.
class CorrectionError implements Exception {
  CorrectionError(this.message);
  final String message;
  @override
  String toString() => 'CorrectionError: $message';
}

List<String> _words(String text) => [
      for (final w in text.toLowerCase().split(RegExp(r"[^a-z0-9'-]+")))
        if (w.isNotEmpty) w
    ];

String _clean(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

class Corrections {
  Corrections._(this._journal, this._clock);

  /// A list held in memory only.
  Corrections.inMemory({DateTime Function()? clock})
      : _journal = null,
        _clock = clock ?? (() => DateTime.now().toUtc());

  /// Opens the list stored in [file], creating it if needed.
  static Corrections open(File file, {DateTime Function()? clock, LineCipher? cipher}) {
    final journal = Journal(file, name: 'corrections', cipher: cipher);
    final list = Corrections._(journal, clock ?? (() => DateTime.now().toUtc()));
    if (!journal.exists) {
      journal.create();
      return list;
    }
    final ops = journal.read((line) {
      try {
        final j = jsonDecode(line) as Map<String, Object?>;
        final op = j['op'], from = j['from'], to = j['to'];
        if (op == 'add' && from is String && to is String) return (from, to as String?);
        if (op == 'remove' && from is String) return (from, null);
        throw const FormatException('Not a correction entry.');
      } on FormatException {
        rethrow;
      } on Object catch (e) {
        throw FormatException('Not a correction entry: $e');
      }
    });
    for (final (from, to) in ops.records) {
      to == null ? list._map.remove(from) : list._map[from] = to;
    }
    return list;
  }

  final Journal? _journal;
  final DateTime Function() _clock;
  final Map<String, String> _map = {};

  /// Every remembered correction, sorted by what the engines write.
  List<Correction> get all => [for (final k in _map.keys.toList()..sort()) Correction(k, _map[k]!)];

  /// Why "[from] -> [to]" may not be remembered, or null if it may.
  static String? whyNot(String from, String to) {
    final f = _clean(from).toLowerCase(), t = _clean(to);
    final fw = _words(f), tw = _words(t);
    if (fw.isEmpty || tw.isEmpty) return 'Both the wrong and the right wording need at least one word.';
    if (f == t.toLowerCase()) return 'The two wordings are the same.';
    if (fw.length > 4 || tw.length > 4) return 'Only short wordings (up to four words) can be remembered.';
    if ([...fw, ...tw].any(isCriticalWord)) {
      return 'This involves a side, number, unit, negation or look-alike word. Those are never corrected automatically.';
    }
    return null;
  }

  /// Remembers that [from] should be written as [to]. Replaces an earlier
  /// correction for the same [from]. Throws [CorrectionError] if it may not
  /// be remembered.
  void add(String from, String to) {
    final why = whyNot(from, to);
    if (why != null) throw CorrectionError(why);
    final f = _clean(from).toLowerCase(), t = _clean(to);
    if (_map[f] == t) return;
    _map[f] = t;
    _journal?.append(jsonEncode({'op': 'add', 'from': f, 'to': t, 'at': _clock().toUtc().toIso8601String()}));
  }

  /// Forgets the correction for [from]. Returns false if there was none.
  bool remove(String from) {
    final f = _clean(from).toLowerCase();
    if (_map.remove(f) == null) return false;
    _journal?.append(jsonEncode({'op': 'remove', 'from': f, 'at': _clock().toUtc().toIso8601String()}));
    return true;
  }

  /// Applies the remembered corrections to [text]. Whole words only; the
  /// capital at the start of a sentence is kept. Returns the new text and
  /// the corrections that were used.
  ({String text, List<Correction> used}) apply(String text) {
    if (_map.isEmpty) return (text: text, used: const []);
    final used = <Correction>[];
    var out = text;
    // Longer wordings first, so "a prox" is handled before "prox".
    final keys = _map.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
    for (final from in keys) {
      final to = _map[from]!;
      final pattern = RegExp(
        "(?<![A-Za-z0-9'-])${from.split(' ').map(RegExp.escape).join(r'\s+')}(?![A-Za-z0-9'-])",
        caseSensitive: false,
      );
      out = out.replaceAllMapped(pattern, (m) {
        final found = m[0]!;
        if (found == to) return found;
        if (!used.contains(Correction(from, to))) used.add(Correction(from, to));
        final capital = found[0] != found[0].toLowerCase() && to[0] == to[0].toLowerCase();
        return capital ? to[0].toUpperCase() + to.substring(1) : to;
      });
    }
    return (text: out, used: used);
  }
}

/// Works out which wording the user replaced with which, from the text
/// [before] and [after] a burst of typing. Returns null when the change is
/// not a simple replacement of a few words (new text added, text deleted, a
/// change across sentences).
({String from, String to})? correctionFromEdit(String before, String after) {
  if (before == after) return null;
  var start = 0;
  while (start < before.length && start < after.length && before.codeUnitAt(start) == after.codeUnitAt(start)) {
    start++;
  }
  var endB = before.length, endA = after.length;
  while (endB > start && endA > start && before.codeUnitAt(endB - 1) == after.codeUnitAt(endA - 1)) {
    endB--;
    endA--;
  }
  // Text only added beside a word, or only removed, is not a correction.
  final rawFrom = before.substring(start, endB), rawTo = after.substring(start, endA);
  if (rawFrom.isEmpty && (rawTo.startsWith(' ') || rawTo.endsWith(' ') || rawTo.contains('\n'))) return null;
  if (rawTo.isEmpty && (rawFrom.startsWith(' ') || rawFrom.endsWith(' ') || rawFrom.contains('\n'))) return null;
  bool wordChar(String s, int i) => i >= 0 && i < s.length && RegExp(r"[A-Za-z0-9'-]").hasMatch(s[i]);
  // Grow the changed region to whole words on both sides.
  while (wordChar(before, start - 1) && wordChar(after, start - 1)) {
    start--;
  }
  while (wordChar(before, endB) || wordChar(after, endA)) {
    if (endB >= before.length && endA >= after.length) break;
    if (wordChar(before, endB) && wordChar(after, endA)) {
      endB++;
      endA++;
    } else {
      break;
    }
  }
  final from = before.substring(start, endB).trim(), to = after.substring(start, endA).trim();
  if (from.isEmpty || to.isEmpty || from.toLowerCase() == to.toLowerCase()) return null;
  if (RegExp(r'[.\n:;!?]').hasMatch(from) || RegExp(r'[.\n:;!?]').hasMatch(to)) return null;
  if (_words(from).isEmpty || _words(to).isEmpty || _words(from).length > 4 || _words(to).length > 4) return null;
  return (from: from, to: to);
}
