/// Macros: a name the radiologist says, and the text it stands for.
///
/// Said as "macro" followed by the name ("macro normal liver"), alone as a sentence, the
/// sentence is replaced by the macro's text, exactly as the user wrote it.
///
/// Safety rules:
/// - Only an explicit "macro ..." sentence is expanded, never a phrase inside
///   ordinary dictation.
/// - A slightly misheard name may still match ("macro normal liva"), but only
///   if every side, number, negation and look-alike word in the name matches
///   exactly: "macro normal left kidney" never inserts "normal right kidney".
/// - Two names that both match about as well insert nothing; the sentence is
///   left as said and flagged.
///
/// Stored like the word list: an append-only, optionally encrypted journal.
library;

import 'dart:convert';
import 'dart:io';

import 'journal.dart';
import 'merge.dart';

class Macro {
  const Macro(this.name, this.text);

  /// What the user says after "macro", in lower case words.
  final String name;

  /// The text inserted, as the user wrote it.
  final String text;

  @override
  bool operator ==(Object other) => other is Macro && other.name == name && other.text == text;
  @override
  int get hashCode => Object.hash(name, text);
}

class MacroError implements Exception {
  MacroError(this.message);
  final String message;
  @override
  String toString() => 'MacroError: $message';
}

/// The result of looking up a spoken "macro ..." sentence.
class MacroMatch {
  const MacroMatch({required this.spokenName, this.macro, this.problem});

  /// The name as heard.
  final String spokenName;

  /// The macro to insert, or null when none matched safely.
  final Macro? macro;

  /// Why nothing was inserted, in plain words.
  final String? problem;
}

/// The name as a list of plain lower-case words ("Normal, liver." -> normal liver).
String macroName(String name) => [
      for (final w in name.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
        if (w.isNotEmpty) w
    ].join(' ');

final _command = RegExp(r'^\s*(?:insert\s+)?macro\b[\s,:.-]*(.*?)[\s.,;:!?]*$', caseSensitive: false);

double _similar(String a, String b) {
  if (a == b) return 1;
  if (a.isEmpty || b.isEmpty) return 0;
  var prev = List.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final cur = List.filled(b.length + 1, i);
    for (var j = 1; j <= b.length; j++) {
      final sub = prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      final ins = cur[j - 1] + 1, del = prev[j] + 1;
      cur[j] = sub < ins ? (sub < del ? sub : del) : (ins < del ? ins : del);
    }
    prev = cur;
  }
  return 1 - prev[b.length] / (a.length > b.length ? a.length : b.length);
}

class Macros {
  Macros._(this._journal, this._clock);

  Macros.inMemory({DateTime Function()? clock})
      : _journal = null,
        _clock = clock ?? (() => DateTime.now().toUtc());

  static Macros open(File file, {DateTime Function()? clock, LineCipher? cipher}) {
    final journal = Journal(file, name: 'macros', cipher: cipher);
    final list = Macros._(journal, clock ?? (() => DateTime.now().toUtc()));
    if (!journal.exists) {
      journal.create();
      return list;
    }
    final ops = journal.read((line) {
      try {
        final j = jsonDecode(line) as Map<String, Object?>;
        final op = j['op'], name = j['name'], text = j['text'];
        if (op == 'add' && name is String && text is String) return (name, text as String?);
        if (op == 'remove' && name is String) return (name, null);
        throw const FormatException('Not a macro entry.');
      } on FormatException {
        rethrow;
      } on Object catch (e) {
        throw FormatException('Not a macro entry: $e');
      }
    });
    for (final (name, text) in ops.records) {
      text == null ? list._map.remove(name) : list._map[name] = text;
    }
    return list;
  }

  final Journal? _journal;
  final DateTime Function() _clock;
  final Map<String, String> _map = {};

  /// Every macro, sorted by name.
  List<Macro> get all => [for (final k in _map.keys.toList()..sort()) Macro(k, _map[k]!)];

  /// Why a macro called [name] with [text] may not be saved, or null if it may.
  static String? whyNot(String name, String text) {
    final n = macroName(name);
    if (n.isEmpty) return 'The name needs at least one word.';
    if (n.split(' ').length > 6) return 'Keep the name to six words or fewer, so it is quick to say.';
    if (text.trim().isEmpty) return 'The macro needs some text.';
    if (text.length > 6000) return 'The text is too long for one macro (6,000 characters at most).';
    return null;
  }

  /// Saves a macro, replacing one with the same name.
  void add(String name, String text) {
    final why = whyNot(name, text);
    if (why != null) throw MacroError(why);
    final n = macroName(name), t = text.trim();
    if (_map[n] == t) return;
    _map[n] = t;
    _journal?.append(jsonEncode({'op': 'add', 'name': n, 'text': t, 'at': _clock().toUtc().toIso8601String()}));
  }

  bool remove(String name) {
    final n = macroName(name);
    if (_map.remove(n) == null) return false;
    _journal?.append(jsonEncode({'op': 'remove', 'name': n, 'at': _clock().toUtc().toIso8601String()}));
    return true;
  }

  /// If [sentence] is a "macro ..." command, which macro it asks for.
  /// Returns null when the sentence is not a macro command at all.
  MacroMatch? match(String sentence) {
    final m = _command.firstMatch(sentence);
    if (m == null) return null;
    final spoken = macroName(m[1]!);
    if (spoken.isEmpty) return const MacroMatch(spokenName: '', problem: 'You said "macro" but no name was heard.');
    final exact = _map[spoken];
    if (exact != null) return MacroMatch(spokenName: spoken, macro: Macro(spoken, exact));
    // Close matches, keeping only names whose critical words are the same.
    List<String> critical(String n) => [for (final w in n.split(' ')) if (isCriticalWord(w)) w];
    final mine = critical(spoken).join(' ');
    final scored = <(double, String)>[
      for (final name in _map.keys)
        if (critical(name).join(' ') == mine) (_similar(spoken, name), name),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    if (scored.isEmpty || scored.first.$1 < 0.75) {
      return MacroMatch(spokenName: spoken, problem: 'No macro is called "$spoken".');
    }
    if (scored.length > 1 && scored[1].$1 >= scored.first.$1 - 0.08) {
      return MacroMatch(spokenName: spoken, problem: '"$spoken" is close to both "${scored[0].$2}" and "${scored[1].$2}", so neither was inserted.');
    }
    final name = scored.first.$2;
    return MacroMatch(spokenName: spoken, macro: Macro(name, _map[name]!));
  }
}
