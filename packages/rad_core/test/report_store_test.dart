import 'dart:io';

import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late ReportStore store;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('rad_core_test_');
    store = ReportStore(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  File journal(String id) => File('${dir.path}${Platform.pathSeparator}$id.journal.jsonl');

  test('every edit is on disk as soon as it is made', () {
    final r = store.create('r1');
    r.append(Section.findings, 'Liver is normal.', source: Source.voice);
    expect(journal('r1').readAsLinesSync(), hasLength(1));
    r.append(Section.impression, 'Normal study.', source: Source.voice);
    expect(journal('r1').readAsLinesSync(), hasLength(2));
  });

  test('a report is rebuilt after the app closes without saving', () {
    final r = store.create('r1')
      ..append(Section.findings, 'Right renal calculus of 6 mm.', source: Source.voice)
      ..append(Section.impression, 'Right renal calculus.', source: Source.voice)
      ..undo();
    // No save call exists. A new store stands in for the app starting again.
    final loaded = ReportStore(dir).load('r1');
    expect(loaded.droppedTail, isFalse);
    expect(loaded.report.text(Section.findings), r.text(Section.findings));
    expect(loaded.report.text(Section.impression), '');
    expect(loaded.report.canRedo, isTrue);
  });

  test('a crash in the middle of writing loses only the unfinished event', () {
    store.create('r1')
      ..append(Section.findings, 'First sentence.', source: Source.voice)
      ..append(Section.findings, ' Second sentence.', source: Source.voice);
    // Simulate the process dying half-way through writing a third event.
    journal('r1').writeAsStringSync('{"type":"edit","at":"2026-01-01T00:0', mode: FileMode.append, flush: true);

    final loaded = ReportStore(dir).load('r1');
    expect(loaded.droppedTail, isTrue);
    expect(loaded.report.text(Section.findings), 'First sentence. Second sentence.');

    // Editing continues cleanly afterwards.
    loaded.report.append(Section.findings, ' Third.', source: Source.voice);
    final again = ReportStore(dir).load('r1');
    expect(again.droppedTail, isFalse);
    expect(again.report.text(Section.findings), 'First sentence. Second sentence. Third.');
  });

  test('damage in the middle of a journal is reported, not hidden', () {
    store.create('r1')
      ..append(Section.findings, 'one', source: Source.voice)
      ..append(Section.findings, ' two', source: Source.voice);
    final lines = journal('r1').readAsLinesSync();
    journal('r1').writeAsStringSync('${lines[0].substring(0, 20)}\n${lines[1]}\n', flush: true);
    expect(() => ReportStore(dir).load('r1'), throwsFormatException);
  });

  test('edits after loading keep being saved', () {
    store.create('r1').append(Section.findings, 'one', source: Source.voice);
    ReportStore(dir).load('r1').report.append(Section.findings, ' two', source: Source.keyboard);
    expect(ReportStore(dir).load('r1').report.text(Section.findings), 'one two');
  });

  test('a signed report stays signed after loading', () {
    store.create('r1')
      ..append(Section.findings, 'x', source: Source.voice)
      ..sign('Dr A');
    final r = ReportStore(dir).load('r1').report;
    expect(r.isSigned, isTrue);
    expect(() => r.append(Section.findings, 'y', source: Source.voice), throwsA(isA<ReportError>()));
  });

  test('a refused edit is not written to disk', () {
    final r = store.create('r1')..append(Section.findings, 'abc', source: Source.voice);
    expect(() => r.edit(Section.findings, 5, 5, 'x', source: Source.keyboard), throwsA(isA<ReportError>()));
    expect(journal('r1').readAsLinesSync(), hasLength(1));
  });

  test('listing, existence and duplicate ids', () {
    store.create('b2');
    store.create('a1');
    expect(store.list(), ['a1', 'b2']);
    expect(store.exists('a1'), isTrue);
    expect(store.exists('zz'), isFalse);
    expect(() => store.create('a1'), throwsStateError);
    expect(() => store.load('zz'), throwsStateError);
  });

  test('ids that could escape the folder are refused', () {
    expect(() => store.create('../evil'), throwsArgumentError);
  });

  test('only an empty report can be removed, and its stamp changes when it is edited', () {
    final dir = Directory.systemTemp.createTempSync('store_delete');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = ReportStore(dir);
    store.create('empty');
    store.deleteEmpty('empty');
    expect(store.exists('empty'), isFalse);
    final r = store.create('full');
    final before = store.stamp('full');
    r.append(Section.findings, 'x', source: Source.voice);
    expect(store.stamp('full'), isNot(before));
    expect(() => store.deleteEmpty('full'), throwsStateError);
    expect(store.exists('full'), isTrue);
  });
}
