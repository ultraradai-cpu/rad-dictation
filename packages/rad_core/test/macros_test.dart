import 'dart:io';

import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  Macros sample() => Macros.inMemory()
    ..add('normal liver', 'Liver is normal in size and echotexture. No focal lesion is seen.')
    ..add('normal left kidney', 'Left kidney is normal in size and position.')
    ..add('normal right kidney', 'Right kidney is normal in size and position.')
    ..add('normal spleen', 'Spleen is normal.')
    ..add('normal spine', 'Normal alignment of the spine.');

  group('matching a spoken macro', () {
    test('an exact name, with any punctuation the engines add', () {
      expect(sample().match('Macro normal liver.')!.macro!.name, 'normal liver');
      expect(sample().match('macro, normal liver')!.macro!.name, 'normal liver');
      expect(sample().match('Insert macro normal liver')!.macro!.name, 'normal liver');
    });
    test('ordinary dictation is not a macro command', () {
      expect(sample().match('The normal liver is seen.'), isNull);
      expect(sample().match('Liver is normal.'), isNull);
    });
    test('a slightly misheard name still matches', () {
      expect(sample().match('macro normal liva')!.macro!.name, 'normal liver');
    });
    test('a side never matches the other side', () {
      expect(sample().match('macro normal left kidney')!.macro!.name, 'normal left kidney');
      final r = sample().match('macro normal left kidny')!;
      expect(r.macro!.name, 'normal left kidney');
      final none = (Macros.inMemory()..add('normal right kidney', 'x')).match('macro normal left kidney')!;
      expect(none.macro, isNull);
      expect(none.problem, contains('No macro'));
    });
    test('two equally close names insert nothing', () {
      final r = sample().match('macro normal sp')!;
      expect(r.macro, isNull);
    });
    test('"macro" with no name is reported', () => expect(sample().match('macro.')!.problem, isNotNull));
  });

  group('storing macros', () {
    test('names are kept as plain lower-case words; a new text replaces the old', () {
      final m = Macros.inMemory()..add('  Normal, Liver ', 'one');
      m.add('normal liver', 'two');
      expect(m.all.single.name, 'normal liver');
      expect(m.all.single.text, 'two');
    });
    test('empty names, empty text and very long names are refused', () {
      expect(() => Macros.inMemory().add('', 'x'), throwsA(isA<MacroError>()));
      expect(() => Macros.inMemory().add('normal', '  '), throwsA(isA<MacroError>()));
      expect(() => Macros.inMemory().add('a b c d e f g', 'x'), throwsA(isA<MacroError>()));
    });
    test('saved and read back, encrypted', () {
      final dir = Directory.systemTemp.createTempSync('macros');
      addTearDown(() => dir.deleteSync(recursive: true));
      final cipher = AesGcmLineCipher(AesGcmLineCipher.newKey());
      final f = File('${dir.path}/m.journal');
      Macros.open(f, cipher: cipher)
        ..add('normal liver', 'Liver is normal.')
        ..add('normal spleen', 'Spleen is normal.')
        ..remove('normal spleen');
      expect(f.readAsStringSync(), isNot(contains('Liver is normal')));
      final back = Macros.open(f, cipher: cipher);
      expect(back.all.map((m) => m.name), ['normal liver']);
    });
  });

  group('in dictation', () {
    final oneSentence = audio([(300, false), (1500, true), (1200, false)]);
    Future<DictationSession> dictate(String said, {String? other}) async {
      final r = Report('t');
      final s = DictationSession(
        report: r,
        macros: sample(),
        controller: TwoPassController(
          live: FakeEngine('live', (c, a) async => said),
          recheck: FakeEngine('strong', (c, a) async => said),
          check: FakeEngine('check', (c, a) async => other ?? said),
          lexicon: SetLexicon(medical: ['liver'], ordinary: ['macro', 'normal']),
        ),
      );
      await s.run(MemoryAudioSource(oneSentence));
      return s;
    }

    test('"macro normal liver" is replaced by the macro text, with no flags', () async {
      final s = await dictate('Macro normal liver.', other: 'Macro normal lever.');
      expect(s.report.text(Section.findings), 'Liver is normal in size and echotexture. No focal lesion is seen.');
      expect(s.sentences.single.macro, 'normal liver');
      expect(s.sentences.single.needsReview, isFalse);
      expect(s.report.events.last.source, Source.macro);
    });
    test('an unknown macro leaves the words and is flagged', () async {
      final s = await dictate('Macro normal pancreas.');
      expect(s.report.text(Section.findings), contains('normal pancreas'));
      expect(s.sentences.single.needsReview, isTrue);
      expect(s.sentences.single.flags.single.reason, contains('No macro'));
    });
    test('spoken punctuation in ordinary dictation becomes marks', () async {
      final s = await dictate('The liver is normal {comma} no focal lesion {full stop}');
      expect(s.report.text(Section.findings), 'The liver is normal, no focal lesion.');
    });
  });
}
