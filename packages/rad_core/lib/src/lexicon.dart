/// What the core knows about words: whether a word is a real word at all, and
/// whether it is a medical term. The app supplies the word lists (a radiology
/// vocabulary plus ordinary English); the core holds no word list of its own.
library;

abstract interface class Lexicon {
  /// True if [word] (lower case) is a real word, medical or ordinary.
  bool knows(String word);

  /// True if [word] (lower case) is a medical term.
  bool isMedical(String word);
}

/// A lexicon held in memory.
class SetLexicon implements Lexicon {
  SetLexicon({required Iterable<String> medical, required Iterable<String> ordinary})
      : _medical = {for (final w in medical) w.toLowerCase()},
        _ordinary = {for (final w in ordinary) w.toLowerCase()};

  final Set<String> _medical;
  final Set<String> _ordinary;

  @override
  bool isMedical(String word) => _has(_medical, word);

  @override
  bool knows(String word) => isMedical(word) || _has(_ordinary, word);

  // A plural or an -ly, -ed, -ing form of a listed word counts as known.
  static bool _has(Set<String> set, String word) {
    if (set.contains(word)) return true;
    for (final (ending, put) in const [('ies', 'y'), ('es', ''), ('s', ''), ('ally', 'al'), ('ly', ''), ('ed', ''), ('ed', 'e'), ('ing', ''), ('ing', 'e')]) {
      if (word.length - ending.length >= 4 && word.endsWith(ending) && set.contains(word.substring(0, word.length - ending.length) + put)) {
        return true;
      }
    }
    return false;
  }
}
