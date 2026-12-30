// Safety sweep: every meaning change (side, number, decimal point, negation,
// look-alike word) made to the re-check's text must come out critical when it is
// merged with a real second-opinion transcript of the same audio.
//
// Fixtures: 20 radiology sentences, and Parakeet's real output for synthetic speech
// of them in four conditions (Indian voice clean, with room noise, 25% faster, US voice).
// Uses the app's shipped word lists.
import 'dart:io';

import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

void main() {
  const lexDir = '../../apps/rad_dictation/assets/lexicon';
  Set<String> words(String f) =>
      File('$lexDir/$f').readAsLinesSync().map((l) => l.trim().toLowerCase()).where((l) => l.isNotEmpty).toSet();
  final lex = SetLexicon(
    medical: {...words('medical.txt'), ...words('medical_extra.txt')},
    ordinary: words('english.txt'),
    phrases: words('phrases.txt'),
  );
  final refs = File('test/fixtures/sweep_sentences.txt').readAsLinesSync();
  const swaps = {
    'left': 'right', 'right': 'left', 'no': '', 'not': '', 'without': 'with', 'hyperechoic': 'hypoechoic',
    'hypoechoic': 'hyperechoic', 'ileum': 'ilium', 'distal': 'proximal', 'increased': 'decreased', 'bilateral': 'unilateral',
    // numbers: changed, given a decimal point, or split
    'two': '3', 'three': '2', 'eighteen': '1.8', 'fourteen': '41', 'nine': '0.9', 'eleven': '1 1', 'twelve': '21',
    'eight': '0.8', 'six': '16',
  };
  for (final cond in ['in_clean', 'in_noise', 'in_fast', 'us_clean']) {
    test('every meaning change is flagged critical ($cond)', () {
      final opinions = File('test/fixtures/sweep_parakeet_$cond.txt').readAsLinesSync();
      final missed = <String>[];
      var total = 0;
      for (var i = 0; i < refs.length; i++) {
        final w = refs[i].split(' ');
        final variants = <String>[
          for (var k = 0; k < w.length; k++)
            if (swaps[w[k].toLowerCase().replaceAll(RegExp(r'[^a-z]'), '')] case final rep?)
              ([...w]..[k] = rep).where((x) => x.isNotEmpty).join(' '),
          'There is no ${refs[i][0].toLowerCase()}${refs[i].substring(1)}',
        ];
        for (final v in variants) {
          total++;
          if (!mergeTranscripts(opinions[i], v, lex).hasCritical) missed.add(v);
        }
      }
      expect(total, greaterThan(40));
      expect(missed, isEmpty, reason: 'unflagged meaning changes');
    });
  }
}
