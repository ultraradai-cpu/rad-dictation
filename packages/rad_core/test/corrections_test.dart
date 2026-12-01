import 'dart:io';
import 'dart:typed_data';

import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  group('remembering', () {
    test('a remembered correction is applied to whole words, keeping a leading capital', () {
      final c = Corrections.inMemory()..add('enclave', 'endplate');
      final r = c.apply('Enclave osteophytes and enclave sclerosis, not enclaves.');
      expect(r.text, 'Endplate osteophytes and endplate sclerosis, not enclaves.');
      expect(r.used, [const Correction('enclave', 'endplate')]);
    });
    test('wordings of several words, and the longer one first', () {
      final c = Corrections.inMemory()
        ..add('hydrourator onephrosis', 'hydroureteronephrosis')
        ..add('milder sites', 'mild ascites');
      expect(c.apply('Right hydrourator  onephrosis with milder sites.').text, 'Right hydroureteronephrosis with mild ascites.');
    });
    test('text with nothing to correct is returned unchanged', () {
      final c = Corrections.inMemory()..add('enclave', 'endplate');
      final r = c.apply('The liver is normal.');
      expect(r.text, 'The liver is normal.');
      expect(r.used, isEmpty);
    });
    test('a side, number, unit, negation or look-alike word is refused', () {
      final c = Corrections.inMemory();
      for (final (from, to) in [('right', 'left'), ('lobe', 'left lobe'), ('eight', 'nine'), ('8', '9'), ('mm', 'cm'), ('know', 'no'), ('ilium', 'ileum'), ('hypoechoic', 'hyperechoic')]) {
        expect(Corrections.whyNot(from, to), isNotNull, reason: '$from -> $to');
        expect(() => c.add(from, to), throwsA(isA<CorrectionError>()));
      }
      expect(c.all, isEmpty);
    });
    test('empty, identical or long wordings are refused', () {
      expect(Corrections.whyNot('', 'x'), isNotNull);
      expect(Corrections.whyNot('Liver', 'liver'), isNotNull);
      expect(Corrections.whyNot('a b c d e', 'x'), isNotNull);
      expect(Corrections.whyNot('thickle', 'thecal'), isNull);
    });
    test('a newer correction replaces an older one, and one can be forgotten', () {
      final c = Corrections.inMemory()
        ..add('thickle', 'thical')
        ..add('thickle', 'thecal');
      expect(c.all, [const Correction('thickle', 'thecal')]);
      expect(c.remove('Thickle'), isTrue);
      expect(c.remove('thickle'), isFalse);
      expect(c.apply('thickle sac').text, 'thickle sac');
    });
    test('the list survives a restart, encrypted', () {
      final dir = Directory.systemTemp.createTempSync('corrections');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/c.journal');
      final cipher = AesGcmLineCipher(Uint8List.fromList(List.generate(32, (i) => i)));
      Corrections.open(file, cipher: cipher)
        ..add('thickle', 'thecal')
        ..add('lever', 'liver')
        ..remove('lever');
      expect(file.readAsStringSync().contains('thecal'), isFalse);
      expect(Corrections.open(file, cipher: cipher).all, [const Correction('thickle', 'thecal')]);
    });
  });

  group('working out a correction from typing', () {
    test('one word replaced by another', () {
      expect(correctionFromEdit('posterior enclave osteophytes', 'posterior endplate osteophytes'), (from: 'enclave', to: 'endplate'));
    });
    test('a small spelling fix inside a word gives the whole words', () {
      expect(correctionFromEdit('anterior thickle sac', 'anterior thecal sac'), (from: 'thickle', to: 'thecal'));
      expect(correctionFromEdit('intravertebral disc', 'intervertebral disc'), (from: 'intravertebral', to: 'intervertebral'));
    });
    test('two words replaced by one', () {
      expect(correctionFromEdit('with milder sites noted', 'with ascites noted'), (from: 'milder sites', to: 'ascites'));
    });
    test('added text, deleted text and changes across sentences are not corrections', () {
      expect(correctionFromEdit('the liver', 'the liver is normal'), isNull);
      expect(correctionFromEdit('the liver is normal', 'the liver'), isNull);
      expect(correctionFromEdit('No lesion. Liver normal', 'No lesion seen. Spleen normal'), isNull);
      expect(correctionFromEdit('same', 'same'), isNull);
      expect(correctionFromEdit('the Liver', 'the liver'), isNull);
    });
  });

  group('in a dictation session', () {
    final lex = SetLexicon(medical: ['endplate', 'osteophytes', 'liver'], ordinary: ['the', 'is', 'normal', 'posterior', 'enclave', 'and', 'seen', 'are']);
    late Report report;
    late DictationSession session;
    late Corrections corrections;
    TwoPassController controller() => TwoPassController(live: FakeEngine('f', (c, a) async => ''), recheck: FakeEngine('r', (c, a) async => ''), lexicon: lex);
    setUp(() {
      report = Report('r');
      corrections = Corrections.inMemory();
      session = DictationSession(report: report, controller: controller(), corrections: corrections);
    });
    SentenceRechecked rechecked(int n, String heard, String better) => SentenceRechecked(n,
        heard: heard, rechecked: better, applied: true, differences: diffWords(heard, better), criticalWords: const [], merged: mergeTranscripts(heard, better, lex));
    String findings() => report.text(Section.findings);

    test('a remembered correction is applied to heard and re-checked text and is reported', () {
      corrections.add('enclave', 'endplate');
      session.handle(SentenceHeard(1, 'posterior enclave osteophytes are seen.'));
      expect(findings(), 'Posterior endplate osteophytes are seen.');
      session.handle(rechecked(1, 'posterior enclave osteophytes are seen.', 'Posterior enclave osteophytes are seen.'));
      expect(findings(), 'Posterior endplate osteophytes are seen.');
      expect(session.sentences.single.autoCorrected, [const Correction('enclave', 'endplate')]);
    });

    test('dictating over a selected word replaces it, in the middle of a sentence', () {
      session.handle(SentenceHeard(1, 'posterior enclave osteophytes are seen.'));
      session.handle(rechecked(1, 'posterior enclave osteophytes are seen.', 'Posterior enclave osteophytes are seen.'));
      session.startRecording(controller());
      session.dictateAt(Section.findings, 10, 7); // "enclave"
      session.handle(SentenceHeard(1, 'Endplate.'));
      expect(findings(), 'Posterior endplate osteophytes are seen.');
      session.handle(rechecked(1, 'Endplate.', 'Endplate.'));
      expect(findings(), 'Posterior endplate osteophytes are seen.');
      expect(session.spokenOver.single.replaced, 'enclave');
      expect(session.spokenOver.single.sentence.text, 'Endplate.');
      // The sentence that was cut into now belongs to the user.
      expect(session.sentences.first.userEdited, isTrue);
    });

    test('dictating at the cursor inserts there, and the next sentence follows it', () {
      report.append(Section.findings, 'First. Last.', source: Source.keyboard);
      session.dictateAt(Section.findings, 6, 0);
      session.handle(SentenceHeard(1, 'the liver is normal.'));
      expect(findings(), 'First. The liver is normal. Last.');
      session.handle(SentenceHeard(2, 'the liver is seen.'));
      expect(findings(), 'First. The liver is normal. The liver is seen. Last.');
      session.handle(rechecked(1, 'the liver is normal.', 'The liver is normal and seen.'));
      expect(findings(), 'First. The liver is normal and seen. The liver is seen. Last.');
    });

    test('without a cursor position, dictation still goes to the end', () {
      report.append(Section.findings, 'First.', source: Source.keyboard);
      session.dictateAt(Section.findings, 0, 0);
      session.dictateAtEnd();
      session.handle(SentenceHeard(1, 'the liver is normal.'));
      expect(findings(), 'First. The liver is normal.');
    });

    test('typing before the cursor position moves it', () {
      report.append(Section.findings, 'First. Last.', source: Source.keyboard);
      session.dictateAt(Section.findings, 6, 0);
      session.userEdit(Section.findings, 0, 0, 'Zero. ');
      session.handle(SentenceHeard(1, 'the liver is normal.'));
      expect(findings(), 'Zero. First. The liver is normal. Last.');
    });
  });

  test('fitInline drops the capital and the full stop only in mid-sentence', () {
    expect(fitInline('Endplate.', before: 'posterior ', after: ' osteophytes'), 'endplate');
    expect(fitInline('The liver is normal.', before: 'First. ', after: ' Last.'), 'The liver is normal.');
    expect(fitInline('CT abdomen.', before: 'on ', after: ' today'), 'CT abdomen');
    expect(fitInline('Endplate.', before: '', after: ''), 'Endplate.');
  });
}
