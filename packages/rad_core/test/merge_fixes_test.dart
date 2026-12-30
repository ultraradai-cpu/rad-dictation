import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

void main() {
  final lex = SetLexicon(
    medical: ['thecal', 'sac', 'ischemia', 'atypical', 'hyperechoic', 'hypoechoic', 'lesion', 'echotexture', 'tirads', 'disc', 'cecum', 'ileum', 'ilium', 'ureteric', 'distal', 'proximal', 'calculus', 'liver', 'hepatic', 'steatosis'],
    ordinary: ['the', 'a', 'is', 'there', 'no', 'significant', 'indentation', 'typical', 'cal', 'of', 'and', 'seen', 'normal', 'in', 'three', 'disk', 'measuring', 'grade'],
    phrases: ['distal ureter', 'distal phalanx'],
  );
  MergedSentence m(String heard, String rechecked) => mergeTranscripts(heard, rechecked, lex);

  group('split words are joined', () {
    test('"the cal sac" becomes "thecal sac" on both sides', () {
      final r = m('no significant thecal sac indentation', 'No significant the cal sac indentation.');
      expect(r.text, 'No significant thecal sac indentation.');
      expect(r.needsReview, isFalse);
    });
    test('"a typical" stays two words: both halves are ordinary words', () {
      expect(joinSplitWords(['a', 'typical', 'lesion'], lex), ['a', 'typical', 'lesion']);
    });
    test('a split word keeps its capital and the punctuation in front', () {
      expect(joinSplitWords(['(The', 'cal', 'sac'], lex), ['(Thecal', 'sac']);
    });
  });

  group('the same thing written differently is not a difference', () {
    test('glued and spaced units', () => expect(m('a 9mm calculus', 'a 9 mm calculus').decisions, isEmpty));
    test('"by" and "x" between numbers', () => expect(m('measuring 18 by 14 mm', 'measuring 18 x 14 mm').decisions, isEmpty));
    test('split and joined medical words', () => expect(m('normal echo texture', 'normal echotexture').needsReview, isFalse));
    test('spelled-out letters', () => expect(m('T-I-R-A-DS three', 'TIRADS 3').needsReview, isFalse));
    test('British and American spelling, disc and disk', () {
      expect(m('the caecum and disk', 'the cecum and disc').decisions, isEmpty);
    });
  });

  group('a garbled look-alike word', () {
    test('a garbled "hyperechoic" is not a critical difference', () {
      final r = m('a hyperkoic lesion', 'a hyperechoic lesion');
      expect(r.text, 'a hyperechoic lesion');
      expect(r.needsReview, isFalse);
    });
    test('a garbled word that starts like the OTHER of the pair stays critical', () {
      final r = m('a hypoitoic lesion', 'a hyperechoic lesion');
      expect(r.hasCritical, isTrue);
    });
    test('a real look-alike word from the other engine stays critical', () {
      expect(m('a hypoechoic lesion', 'a hyperechoic lesion').hasCritical, isTrue);
    });
    test('"distaluretic" supports "distal ureteric", not "proximal"', () {
      expect(m('a distaluretic calculus', 'a distal ureteric calculus').needsReview, isFalse);
    });
    test('a garbled word next to a number difference stays critical', () {
      expect(m('a hyperkoic 8 mm lesion', 'a hyperechoic 9 mm lesion').hasCritical, isTrue);
    });
    test('ileum against a garble as close to ilium stays critical', () {
      expect(m('the illium', 'the ileum').hasCritical, isTrue);
    });
  });

  test('no phrase-continuation flag after a number', () {
    expect(m('grade 2 hepatics deotosis', 'grade 2 hepatic steatosis').needsReview, isFalse);
  });

  group('meaning changes that look alike when spaces are removed stay critical', () {
    final full = SetLexicon(
      medical: ['nodular', 'lesion', 'nodes', 'renal', 'pelvis', 'kidney', 'disc'],
      ordinary: ['measuring', 'a', 'focus', 'there', 'is', 'seen', 'the', 'no', 'normal'],
    );
    for (final (other, kept) in [
      ('measuring 1.5 cm', 'measuring 15 cm'),
      ('measuring 15 cm', 'measuring 1.5 cm'),
      ('measuring 2 3 cm', 'measuring 23 cm'),
      ('C5 6 disc', 'C56 disc'),
      ('no dular lesion', 'nodular lesion'),
      ('there is no des seen', 'there is nodes seen'),
      ('the renalpelvis', 'the right renal pelvis'),
      ('the kidnee is normal', 'the left kidney is normal'),
      ('a lefft lesion', 'a right lesion'),
      ('bilateral lesion', 'unilateral lesion'),
    ]) {
      test('"$other" against "$kept"', () => expect(mergeTranscripts(other, kept, full).hasCritical, isTrue));
    }
  });
}
