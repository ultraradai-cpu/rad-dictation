import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  final lex = SetLexicon(
    medical: ['lordotic', 'stenosis', 'lytic', 'sclerotic', 'thecal', 'sac', 'liver', 'kidney', 'lesion', 'calculus', 'hepatomegaly', 'splenomegaly', 'effusion', 'osseous', 'canal', 'foraminal'],
    ordinary: ['the', 'is', 'are', 'of', 'in', 'a', 'normal', 'curvature', 'with', 'and', 'seen', 'noted', 'shows', 'central', 'severe', 'light', 'sick', 'measures', 'there', 'mild', 'narrowing', 'flavor', 'or', 'hypertrophy', 'lever', 'river', 'sack'],
    phrases: ['ligamentum flavum', 'ligamentum nuchae', 'ligamentum teres hepatis', 'severe stenosis', 'normal variant'],
  );
  MergedSentence m(String heard, String rechecked) => mergeTranscripts(heard, rechecked, lex);

  group('agreeing engines', () {
    test('identical text is kept with no decisions', () {
      final r = m('the liver is normal', 'The liver is normal.');
      expect(r.text, 'The liver is normal.');
      expect(r.decisions, isEmpty);
      expect(r.needsReview, isFalse);
    });
  });

  group('one engine wrote a non-word', () {
    test('the re-check wins when the fast engine wrote a non-word, with no flag', () {
      final r = m('normal cervical odotic curvature', 'normal cervical lordotic curvature');
      expect(r.text, contains('lordotic'));
      expect(r.needsReview, isFalse);
      expect(r.decisions.single.chosen, Chosen.rechecked);
    });
    test('the fast engine wins when the re-check wrote a non-word, with no flag', () {
      final r = m('lytic sclerotic osseous lesion', 'lytic exclerotic osseous lesion');
      expect(r.text, 'lytic sclerotic osseous lesion');
      expect(r.decisions.single.chosen, Chosen.heard);
      expect(r.needsReview, isFalse);
    });
    test('when neither wrote a known word it is flagged for review', () {
      final r = m('the thickle sac', 'the theecal sac');
      expect(r.flags.single.importance, Importance.review);
    });
  });

  group('differences that are never settled silently', () {
    test('a side', () {
      final r = m('calculus in the left kidney', 'calculus in the right kidney');
      expect(r.hasCritical, isTrue);
      expect(r.flags.single.heard, 'left');
      expect(r.flags.single.rechecked, 'right');
    });
    test('a negation heard by only one engine', () {
      final r = m('no lesion is seen', 'lesion is seen');
      expect(r.hasCritical, isTrue);
    });
    test('a number', () {
      expect(m('measures 3.5 cm', 'measures 3.6 cm').hasCritical, isTrue);
    });
    test('a unit', () {
      expect(m('measures 8 mm', 'measures 8 cm').hasCritical, isTrue);
    });
    test('a look-alike pair, even though both are real words', () {
      final r = m('mild effusion is seen', 'mild perfusion is seen');
      expect(r.hasCritical, isTrue);
    });
    test('a critical difference is flagged even when one side is a non-word', () {
      expect(m('hyperachoic lesion', 'hypoechoic lesion').hasCritical, isTrue);
    });
  });

  group('real words on both sides', () {
    test('different medical terms are flagged for review', () {
      final r = m('there is hepatomegaly', 'there is splenomegaly');
      expect(r.flags.single.importance, Importance.review);
    });
    test('an ordinary wording difference is not flagged', () {
      final r = m('the liver is normal', 'the liver are normal');
      expect(r.decisions, hasLength(1));
      expect(r.needsReview, isFalse);
    });
    test('a plural of a known word counts as known', () {
      expect(m('sclerotic lesions are seen', 'sclerotic lesion are seen').needsReview, isTrue); // both medical: review
      expect(lex.knows('lesions'), isTrue);
    });
  });

  group('hesitation sounds', () {
    test('are left out of the merged text and counted', () {
      final r = m('uh the liver is um normal', 'the liver is normal');
      expect(r.text, 'the liver is normal');
      expect(r.decisions, isEmpty);
      expect(r.fillersRemoved, greaterThan(0));
    });
    test('mm is a unit, not a hesitation sound', () {
      expect(m('measures 8 mm', 'measures 8 mm').text, 'measures 8 mm');
    });
  });

  group('spinal levels', () {
    test('run-together levels are not a difference', () {
      final r = m('at C5C6 and C6C7', 'at C5, C6 and C6, C7');
      expect(r.decisions, isEmpty);
    });
    test('a level heard by only one engine is critical', () {
      expect(m('in C4 C5 C6 and C7', 'in C4 C5 and C7').hasCritical, isTrue);
    });
  });

  group('medical phrases', () {
    test('ordinary words beating a non-word after a phrase head are flagged, not accepted in silence', () {
      final r = m('or ligamentum flavor and hypertrophy is seen', 'or ligamentum flavan hypertrophy is seen');
      expect(r.needsReview, isTrue);
      expect(r.flags.single.importance, Importance.review);
      expect(r.flags.single.reason, contains('flavum'));
    });
    test('a word that completes the phrase is accepted without a flag', () {
      final r = m('or ligamentum flavan hypertrophy', 'or ligamentum flavum hypertrophy');
      expect(r.text, contains('ligamentum flavum'));
      expect(r.needsReview, isFalse);
    });
    test('words that start no phrase are unaffected', () {
      expect(m('the liver is normel', 'the liver is normal').needsReview, isFalse);
    });
    test('an everyday word that also starts a phrase does not trigger the check', () {
      // "normal" starts "normal variant", but almost anything can follow "normal".
      expect(m('normal cervical odotic curvature', 'normal cervical lordotic curvature').needsReview, isFalse);
      expect(m('normal curvatur is seen', 'normal curvature is seen').needsReview, isFalse);
    });
    test('the lexicon lists what may follow a phrase head', () {
      expect(lex.continuations('ligamentum'), {'flavum', 'nuchae', 'teres'});
      expect(lex.continuations('liver'), isEmpty);
    });
  });

  group('several differences in one sentence', () {
    test('each is decided on its own', () {
      final r = m('severe osteocentral canal scenosis in the left kidney', 'severe osseous central canal stenosis in the right kidney');
      expect(r.text, contains('osseous central canal stenosis'));
      expect(r.flags, hasLength(1)); // only the side
      expect(r.flags.single.importance, Importance.critical);
      expect(r.decisions.length, greaterThanOrEqualTo(3));
    });
  });

  group('in the controller', () {
    final oneSentence = audio([(300, false), (1500, true), (1200, false)]);
    test('with a lexicon the merged text is shown and only important differences are flagged', () async {
      final live = FakeEngine('fast', (c, a) async => 'uh normal cervical odotic curvature');
      final recheck = FakeEngine('strong', (c, a) async => 'normal cervical lordotic curvature');
      final r = (await TwoPassController(live: live, recheck: recheck, lexicon: lex).run(MemoryAudioSource(oneSentence)).toList()).whereType<SentenceRechecked>().single;
      expect(r.enginesDisagree, isTrue);
      expect(r.needsReview, isFalse);
      expect(r.text, 'normal cervical lordotic curvature');
    });
    test('without a lexicon every disagreement still needs review', () async {
      final live = FakeEngine('fast', (c, a) async => 'normal cervical odotic curvature');
      final recheck = FakeEngine('strong', (c, a) async => 'normal cervical lordotic curvature');
      final r = (await TwoPassController(live: live, recheck: recheck).run(MemoryAudioSource(oneSentence)).toList()).whereType<SentenceRechecked>().single;
      expect(r.merged, isNull);
      expect(r.needsReview, isTrue);
      expect(r.text, 'normal cervical lordotic curvature');
    });
  });

  group('the same thing written two ways is not a difference', () {
    test('number words and digits', () {
      final r = m('measures 8 mm', 'measures eight mm');
      expect(r.needsReview, isFalse);
    });
    test('long and short units', () {
      final r = m('measures 11 centimeters.', 'measures 11 cm');
      expect(r.needsReview, isFalse);
    });
    test('spinal levels with and without a hyphen', () {
      final r = m('at C4, C5, C5 C6 and C6 C7', 'at C4-C5, C5-C6 and C6-C7');
      expect(r.needsReview, isFalse);
    });
    test('x joined to the number', () {
      final r = m('10 x 8 mm', '10 x8 mm');
      expect(r.needsReview, isFalse);
    });
    test('a different number is still critical', () {
      final r = m('measures 8 mm', 'measures nine mm');
      expect(r.hasCritical, isTrue);
    });
    test('a different level is still critical', () {
      final r = m('at C4 C5', 'at C5-C6');
      expect(r.hasCritical, isTrue);
    });
    test('a different unit is still critical', () {
      final r = m('measures 8 mm', 'measures 8 centimeters');
      expect(r.hasCritical, isTrue);
    });
  });

  group('explained mishearings are settled without a flag', () {
    test('an everyday word that sounds like the medical term the re-check wrote', () {
      final r = m('the lever is normal', 'the liver is normal');
      expect(r.needsReview, isFalse);
      expect(r.text, 'the liver is normal');
    });
    test('the same the other way round keeps the fast engine', () {
      final r = m('the liver is normal', 'the lever is normal');
      expect(r.needsReview, isFalse);
      expect(r.text, 'the liver is normal');
    });
    test('the re-check engine completing a known phrase', () {
      final r = m('ligamentum flavor and hypertrophy', 'ligamentum flavum hypertrophy');
      expect(r.needsReview, isFalse);
      expect(r.text, 'ligamentum flavum hypertrophy');
    });
    test('two different medical terms are still flagged', () {
      expect(m('the liver is normal', 'the kidney is normal').needsReview, isTrue);
    });
    test('an everyday word that does not sound like the term is still flagged', () {
      expect(m('the light is normal', 'the kidney is normal').needsReview, isTrue);
    });
  });
}
