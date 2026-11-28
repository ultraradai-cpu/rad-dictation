import 'dart:io';

import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

void main() {
  final base = SetLexicon(
    medical: ['liver', 'kidney', 'sac', 'ureter'],
    ordinary: ['the', 'is', 'normal', 'anterior', 'indentation', 'with', 'of', 'sign', 'right', 'left', 'no', 'seen'],
  );
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('personal_words'));
  tearDown(() => dir.deleteSync(recursive: true));
  File file() => File('${dir.path}/words.jsonl');

  group('the list', () {
    test('adds, removes and reports terms', () {
      final p = PersonalWords.inMemory();
      expect(p.add('Thecal'), isTrue);
      expect(p.add('thecal '), isFalse);
      expect(p.add('hydroureteronephrosis'), isTrue);
      expect(p.terms, ['hydroureteronephrosis', 'thecal']);
      expect(p.remove('THECAL'), isTrue);
      expect(p.remove('thecal'), isFalse);
      expect(p.contains('thecal'), isFalse);
    });
    test('refuses an empty term', () {
      expect(() => PersonalWords.inMemory().add(' . '), throwsA(isA<PersonalWordError>()));
    });
    test('is the same after the app restarts', () {
      PersonalWords.open(file())
        ..add('thecal')
        ..add('string of beads sign')
        ..add('mistake')
        ..remove('mistake');
      final again = PersonalWords.open(file());
      expect(again.terms, ['string of beads sign', 'thecal']);
    });
    test('a half-written last line is ignored', () {
      PersonalWords.open(file()).add('thecal');
      file().writeAsStringSync('{"op":"add","te', mode: FileMode.append);
      expect(PersonalWords.open(file()).terms, ['thecal']);
    });
    test('damage in the middle is reported, not hidden', () {
      file().writeAsStringSync('garbage\n{"op":"add","term":"thecal","at":"2026-01-01T00:00:00Z"}\n');
      expect(() => PersonalWords.open(file()), throwsFormatException);
    });
  });

  group('with the lexicon', () {
    test('a personal word becomes a known medical word at once', () {
      final p = PersonalWords.inMemory();
      final lex = PersonalLexicon(base, p);
      expect(lex.knows('thecal'), isFalse);
      p.add('thecal');
      expect(lex.knows('thecal'), isTrue);
      expect(lex.isMedical('thecal'), isTrue);
      p.remove('thecal');
      expect(lex.knows('thecal'), isFalse);
    });
    test('a personal phrase gives a continuation; its everyday words stay everyday', () {
      final p = PersonalWords.inMemory()..add('beads sign');
      final lex = PersonalLexicon(base, p);
      expect(lex.continuations('beads'), {'sign'});
      expect(lex.isMedical('beads'), isTrue);
      expect(lex.isMedical('sign'), isFalse);
      expect(lex.isOrdinary('sign'), isTrue);
    });
    test('the merge stops flagging a correct word once it is added', () {
      final p = PersonalWords.inMemory();
      final lex = PersonalLexicon(base, p);
      expect(mergeTranscripts('anterior thickle sac indentation', 'anterior thecal sac indentation', lex).needsReview, isTrue);
      p.add('thecal');
      final m = mergeTranscripts('anterior thickle sac indentation', 'anterior thecal sac indentation', lex);
      expect(m.needsReview, isFalse);
      expect(m.text, 'anterior thecal sac indentation');
    });
    test('a personal word never lowers a critical flag', () {
      final p = PersonalWords.inMemory()..add('left')..add('right')..add('no');
      final lex = PersonalLexicon(base, p);
      expect(mergeTranscripts('the right kidney is normal', 'the left kidney is normal', lex).hasCritical, isTrue);
    });
    test('unknown words are offered once each, numbers and levels left out', () {
      final lex = PersonalLexicon(base, PersonalWords.inMemory());
      expect(unknownWords('The thecal sac is normal at C4-C5, 8 mm. Thecal.', lex), ['thecal']);
    });
  });
}
