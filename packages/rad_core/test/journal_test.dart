import 'dart:io';
import 'dart:typed_data';

import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('journal'));
  tearDown(() => dir.deleteSync(recursive: true));
  final key = Uint8List.fromList(List.generate(32, (i) => i));
  final otherKey = Uint8List.fromList(List.generate(32, (i) => 255 - i));

  group('line cipher', () {
    test('opens what it sealed, and the sealed text does not show the words', () {
      final c = AesGcmLineCipher(key);
      final sealed = c.seal('right renal calculus 8 mm', context: 'a:0');
      expect(sealed.contains('renal'), isFalse);
      expect(c.open(sealed, context: 'a:0'), 'right renal calculus 8 mm');
    });
    test('the same line sealed twice looks different', () {
      final c = AesGcmLineCipher(key);
      expect(c.seal('x', context: 'a:0'), isNot(c.seal('x', context: 'a:0')));
    });
    test('a wrong key, a changed line or a moved line is refused', () {
      final c = AesGcmLineCipher(key);
      final sealed = c.seal('no fracture', context: 'a:0');
      expect(() => AesGcmLineCipher(otherKey).open(sealed, context: 'a:0'), throwsFormatException);
      expect(() => c.open(sealed, context: 'a:1'), throwsFormatException);
      final changed = sealed.substring(0, sealed.length - 6) + (sealed.endsWith('AAAA==') ? 'BBBB==' : 'AAAA==');
      expect(() => c.open(changed, context: 'a:0'), throwsFormatException);
      expect(() => c.open('plain text', context: 'a:0'), throwsFormatException);
    });
    test('the key must be 32 bytes', () {
      expect(() => AesGcmLineCipher(Uint8List(16)), throwsArgumentError);
      expect(AesGcmLineCipher.newKey().length, 32);
    });
  });

  group('encrypted report store', () {
    test('a report comes back the same, and the file holds no readable text', () {
      final store = ReportStore(dir, cipher: AesGcmLineCipher(key));
      final r = store.create('r1');
      r.append(Section.findings, 'Right renal calculus.', source: Source.voice);
      r.append(Section.impression, 'Nephrolithiasis.', source: Source.keyboard);
      final raw = File('${dir.path}/r1.journal.jsonl').readAsStringSync();
      expect(raw.contains('renal'), isFalse);
      expect(raw.contains('findings'), isFalse);
      final again = ReportStore(dir, cipher: AesGcmLineCipher(key)).load('r1');
      expect(again.report.text(Section.findings), 'Right renal calculus.');
      expect(again.report.text(Section.impression), 'Nephrolithiasis.');
      again.report.append(Section.impression, ' Follow up.', source: Source.keyboard);
      expect(ReportStore(dir, cipher: AesGcmLineCipher(key)).load('r1').report.text(Section.impression), 'Nephrolithiasis. Follow up.');
    });
    test('the wrong key cannot open it', () {
      ReportStore(dir, cipher: AesGcmLineCipher(key)).create('r1').append(Section.findings, 'x', source: Source.voice);
      expect(() => ReportStore(dir, cipher: AesGcmLineCipher(otherKey)).load('r1'), throwsFormatException);
      expect(() => ReportStore(dir).load('r1'), throwsFormatException);
    });
    test('swapping two lines is detected', () {
      final r = ReportStore(dir, cipher: AesGcmLineCipher(key)).create('r1');
      r.append(Section.findings, 'a', source: Source.voice);
      r.append(Section.findings, 'b', source: Source.voice);
      final f = File('${dir.path}/r1.journal.jsonl');
      final lines = f.readAsStringSync().trim().split('\n');
      f.writeAsStringSync('${lines[1]}\n${lines[0]}\n');
      expect(() => ReportStore(dir, cipher: AesGcmLineCipher(key)).load('r1'), throwsFormatException);
    });
    test('a line copied from another report is detected', () {
      final store = ReportStore(dir, cipher: AesGcmLineCipher(key));
      store.create('r1').append(Section.findings, 'a', source: Source.voice);
      store.create('r2').append(Section.findings, 'b', source: Source.voice);
      File('${dir.path}/r2.journal.jsonl').writeAsStringSync(File('${dir.path}/r1.journal.jsonl').readAsStringSync());
      expect(() => store.load('r2'), throwsFormatException);
    });
    test('a half-written last line is dropped and saving carries on', () {
      final store = ReportStore(dir, cipher: AesGcmLineCipher(key));
      store.create('r1').append(Section.findings, 'kept', source: Source.voice);
      File('${dir.path}/r1.journal.jsonl').writeAsStringSync('v1:AAAA', mode: FileMode.append);
      final loaded = store.load('r1');
      expect(loaded.droppedTail, isTrue);
      loaded.report.append(Section.findings, ' more', source: Source.voice);
      expect(store.load('r1').report.text(Section.findings), 'kept more');
    });
  });

  test('an encrypted personal word list comes back the same and is unreadable on disk', () {
    final f = File('${dir.path}/words.jsonl');
    PersonalWords.open(f, cipher: AesGcmLineCipher(key))
      ..add('thecal')
      ..add('mistake')
      ..remove('mistake');
    expect(f.readAsStringSync().contains('thecal'), isFalse);
    expect(PersonalWords.open(f, cipher: AesGcmLineCipher(key)).terms, ['thecal']);
    expect(() => PersonalWords.open(f, cipher: AesGcmLineCipher(otherKey)), throwsFormatException);
  });
}
