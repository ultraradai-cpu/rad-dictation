/// What the core knows about words: whether a word is a real word at all, and
/// whether it is a medical term. The app supplies the word lists (a radiology
/// vocabulary plus ordinary English); the core holds no word list of its own.
library;

abstract interface class Lexicon {
  /// True if [word] (lower case) is a real word, medical or ordinary.
  bool knows(String word);

  /// True if [word] (lower case) is a medical term.
  bool isMedical(String word);

  /// True if [word] (lower case) is an ordinary English word, whether or not
  /// it is also a medical term ("cervical", "fracture").
  bool isOrdinary(String word);

  /// The words that follow [word] in known medical phrases. For "ligamentum"
  /// this might be {flavum, nuchae, teres}. Empty when [word] starts no phrase.
  Set<String> continuations(String word);
}

/// A lexicon held in memory.
class SetLexicon implements Lexicon {
  /// [phrases] are medical terms of two or more words, such as
  /// "ligamentum flavum". The first two words give the expected continuation;
  /// every word of four letters or more also counts as a medical word.
  SetLexicon({required Iterable<String> medical, required Iterable<String> ordinary, Iterable<String> phrases = const []})
      : _medical = {for (final w in medical) w.toLowerCase()},
        _ordinary = {for (final w in ordinary) w.toLowerCase()} {
    for (final p in phrases) {
      final w = p.toLowerCase().trim().split(RegExp(r'\s+'));
      if (w.length >= 2) _next.putIfAbsent(w[0], () => {}).add(w[1]);
      _medical.addAll(w.where((x) => x.length >= 4)); // the words of a medical phrase are medical words
    }
  }

  final Set<String> _medical;
  final Set<String> _ordinary;
  final Map<String, Set<String>> _next = {};

  @override
  Set<String> continuations(String word) => _next[word] ?? const {};

  @override
  bool isMedical(String word) => _has(_medical, word);

  @override
  bool isOrdinary(String word) => _has(_ordinary, word);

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
