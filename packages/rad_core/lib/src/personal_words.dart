/// The radiologist's own word list: terms the shipped vocabulary does not
/// have (a rare diagnosis, a local drug name, a referring doctor's name).
///
/// The list is a journal file. Every add and remove is appended and flushed,
/// so nothing is lost if the app stops, and the file shows when each term was
/// added. A personal word only stops a correct word being flagged as unknown.
/// It never lowers a critical flag: sides, numbers, units, negations and
/// look-alike pairs are checked before any word list is consulted.
library;

import 'dart:convert';
import 'dart:io';

import 'lexicon.dart';

/// Thrown when a term cannot be added.
class PersonalWordError implements Exception {
  PersonalWordError(this.message);
  final String message;
  @override
  String toString() => 'PersonalWordError: $message';
}

class PersonalWords {
  PersonalWords._(this._file, this._clock);

  /// A list held in memory only. For tests, and before a file is chosen.
  PersonalWords.inMemory({DateTime Function()? clock})
      : _file = null,
        _clock = clock ?? (() => DateTime.now().toUtc());

  /// Opens the list stored in [file], creating it if it does not exist. A
  /// half-written last line (the app stopped mid-write) is ignored; damage
  /// anywhere else throws a [FormatException].
  static PersonalWords open(File file, {DateTime Function()? clock}) {
    final list = PersonalWords._(file, clock ?? (() => DateTime.now().toUtc()));
    if (!file.existsSync()) {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('', flush: true);
      return list;
    }
    final lines = const LineSplitter().convert(file.readAsStringSync());
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].trim().isEmpty) continue;
      try {
        final j = jsonDecode(lines[i]) as Map<String, Object?>;
        final term = j['term']! as String;
        switch (j['op']) {
          case 'add':
            list._terms.add(term);
          case 'remove':
            list._terms.remove(term);
          default:
            throw FormatException('Unknown operation: ${j['op']}');
        }
      } on Object {
        if (i == lines.length - 1) break;
        throw FormatException('Personal word list ${file.path} is damaged at line ${i + 1}.');
      }
    }
    list._rebuild();
    return list;
  }

  final File? _file;
  final DateTime Function() _clock;
  final Set<String> _terms = {};
  final Set<String> _words = {};
  final Map<String, Set<String>> _next = {};

  /// Every term, one word or several, in lower case, sorted.
  List<String> get terms => _terms.toList()..sort();

  bool contains(String term) => _terms.contains(_clean(term));

  /// Adds [term] (one word or a phrase). Returns false if it was already there.
  bool add(String term) {
    final t = _clean(term);
    if (t.isEmpty) throw PersonalWordError('A term needs at least one letter.');
    if (t.length > 80) throw PersonalWordError('A term can be at most 80 characters.');
    if (!_terms.add(t)) return false;
    _write('add', t);
    _rebuild();
    return true;
  }

  /// Removes [term]. Returns false if it was not in the list.
  bool remove(String term) {
    final t = _clean(term);
    if (!_terms.remove(t)) return false;
    _write('remove', t);
    _rebuild();
    return true;
  }

  /// True if [word] is a personal word or a word of a personal phrase.
  bool hasWord(String word) => _words.contains(word);

  /// Words that follow [word] in personal phrases.
  Set<String> continuations(String word) => _next[word] ?? const {};

  static String _clean(String term) =>
      term.toLowerCase().replaceAll(RegExp(r"[^a-z0-9' -]"), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  void _write(String op, String term) {
    _file?.writeAsStringSync('${jsonEncode({'op': op, 'term': term, 'at': _clock().toUtc().toIso8601String()})}\n',
        mode: FileMode.append, flush: true);
  }

  void _rebuild() {
    _words.clear();
    _next.clear();
    for (final t in _terms) {
      final w = t.split(' ');
      _words.addAll(w);
      if (w.length >= 2) _next.putIfAbsent(w[0], () => {}).add(w[1]);
    }
  }
}

/// [base] with the user's [personal] words on top. A term added to [personal]
/// takes effect on the next sentence; nothing needs to be rebuilt.
class PersonalLexicon implements Lexicon {
  PersonalLexicon(this.base, this.personal);

  final Lexicon base;
  final PersonalWords personal;

  // A word of a personal phrase that is an everyday word ("of", "sign") stays an everyday word.
  bool _own(String word) => personal.hasWord(word) && !base.isOrdinary(word);

  @override
  bool knows(String word) => base.knows(word) || personal.hasWord(word);

  @override
  bool isMedical(String word) => base.isMedical(word) || _own(word);

  @override
  bool isOrdinary(String word) => base.isOrdinary(word);

  @override
  Set<String> continuations(String word) {
    final a = base.continuations(word), b = personal.continuations(word);
    return b.isEmpty ? a : {...a, ...b};
  }
}

/// The words in [text] that [lexicon] does not know, in order, without
/// repeats. The app can offer these as "add to my words" once the user has
/// accepted the sentence. Numbers and spinal levels are left out.
List<String> unknownWords(String text, Lexicon lexicon) {
  final out = <String>[];
  for (final w in text.toLowerCase().split(RegExp(r"[^a-z0-9']+"))) {
    if (w.length < 3 || RegExp(r'\d').hasMatch(w)) continue;
    if (!lexicon.knows(w) && !out.contains(w)) out.add(w);
  }
  return out;
}
