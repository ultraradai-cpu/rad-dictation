// Checks written during the full audit (docs/audit.md). Each test states the
// behaviour the app must have; several failed when first written.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rad_core/rad_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rad_dictation/src/home_page.dart';
import 'package:rad_dictation/src/recovery_page.dart';
import 'package:rad_dictation/src/theme.dart';
import 'package:rad_dictation/src/services.dart';

import 'real_fonts.dart';

void main() {
  setUpAll(() async {
    if (haveRealFonts) await loadRealFonts();
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  final keyA = Uint8List.fromList(List.generate(32, (i) => i));
  final keyB = Uint8List.fromList(List.generate(32, (i) => 255 - i));
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('rad_audit'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<AppServices> open(Uint8List key) =>
      AppServices.start(keyStore: FixedKeyStore(key), dataDirectory: dir);

  // Concurrency: two copies of the app on the same data.
  test('a second copy of the app on the same data is refused, not allowed to write', () async {
    final first = await open(keyA);
    await expectLater(open(keyA), throwsA(isA<AlreadyRunning>()));
    first.close();
    final again = await open(keyA); // after the first closes, it opens normally
    again.close();
  });

  test('two writers on one report would make it unreadable (why the guard above matters)', () {
    final store = ReportStore(
      Directory('${dir.path}/r'),
      cipher: AesGcmLineCipher(keyA),
    );
    store.create('r1').append(Section.findings, 'a', source: Source.voice);
    final one = store.load('r1').report, two = store.load('r1').report;
    one.append(Section.findings, 'b', source: Source.voice);
    two.append(Section.findings, 'c', source: Source.voice);
    expect(() => store.load('r1'), throwsFormatException);
  });

  // Lifecycle / data loss: the key that unlocks everything goes missing.
  test(
    'with the key missing, existing reports are not locked out by a new key',
    () async {
      final first = await open(keyA);
      first.store
          .create('r1')
          .append(Section.findings, 'kept', source: Source.voice);
      first.words.add('thecal');
      first.close();
      final store = MemoryKeyStore();
      await expectLater(
        AppServices.start(keyStore: store, dataDirectory: dir),
        throwsA(isA<KeyMissing>()),
      );
      expect(
        store.saved,
        isNull,
        reason: 'no new key may be written over data that needs the old one',
      );
    },
  );

  test('the recovery key restores access on a new computer or after a Windows reset', () async {
    final first = await open(keyA);
    first.store
        .create('r1')
        .append(Section.findings, 'kept', source: Source.voice);
    final code = recoveryCode(keyA);
    first.close();
    final store = MemoryKeyStore();
    await store.restore(code);
    final again = await AppServices.start(keyStore: store, dataDirectory: dir);
    expect(again.store.load('r1').report.text(Section.findings), 'kept');
    again.close();
    expect(() => keyFromRecoveryCode('not a code'), throwsFormatException);
  });

  test('the wrong key is reported as the wrong key, not as damage', () async {
    final first = await open(keyA);
    first.words.add('thecal');
    first.close();
    await expectLater(open(keyB), throwsA(isA<KeyMissing>()));
  });

  // Failed states: a damaged side file must not lock the radiologist out of every report.
  test('a damaged word list is set aside and the app still opens', () async {
    final first = await open(keyA);
    first.words.add('thecal');
    first.words.add('hilum');
    first.store
        .create('r1')
        .append(Section.findings, 'kept', source: Source.voice);
    first.close();
    final f = File('${dir.path}/my_words.journal');
    final lines = f.readAsLinesSync();
    f.writeAsStringSync('${lines[0]}\ngarbage\n${lines[1]}\n');
    final again = await open(keyA);
    expect(again.store.load('r1').report.text(Section.findings), 'kept');
    expect(again.startupWarnings.single, contains('word list'));
    expect(
      Directory(dir.path)
          .listSync()
          .any((e) => e.path.contains('my_words.journal.damaged')),
      isTrue,
    );
    again.close();
  });

  // Lifecycle: abandoned empty reports.
  test('an empty report that was opened and left is removed', () async {
    final s = await open(keyA);
    s.store.create('r-20261203-090000');
    expect(s.discardIfEmpty('r-20261203-090000'), isTrue);
    expect(s.store.exists('r-20261203-090000'), isFalse);
    s.store
        .create('r-20261203-090100')
        .append(Section.findings, 'x', source: Source.keyboard);
    expect(s.discardIfEmpty('r-20261203-090100'), isFalse);
    s.close();
  });

  // Performance: the report list with a year of reports.
  test('the report list builds quickly with 1,000 reports', () async {
    final s = await open(keyA);
    for (var i = 0; i < 1000; i++) {
      final r = s.store.create('r-20261203-${i.toString().padLeft(6, '0')}');
      r.append(Section.technique, 'USG abdomen.', source: Source.template);
      r.append(
        Section.findings,
        'Liver is normal in size and echotexture. No focal lesion. ' * 6,
        source: Source.voice,
      );
      r.append(Section.impression, 'Normal study.', source: Source.voice);
    }
    List<ReportSummary> build() => [
      for (final id in s.store.list())
        s.summary(id, () => ReportSummary.of(s.store, id)),
    ];
    final first = Stopwatch()..start();
    expect(build(), hasLength(1000));
    first.stop();
    // Returning to the list after editing one report reads only that one again.
    s.store
        .load(s.store.list().first)
        .report
        .append(Section.impression, ' Edited.', source: Source.keyboard);
    final again = Stopwatch()..start();
    final list = build();
    again.stop();
    expect(list.where((r) => r.preview.isNotEmpty), hasLength(1000));
    // ignore: avoid_print
    print(
      'AUDIT: report list of 1000, first ${first.elapsedMilliseconds} ms, after an edit ${again.elapsedMilliseconds} ms',
    );
    expect(again.elapsedMilliseconds, lessThan(300));
    s.close();
  });

  testWidgets(
    'the locked screen takes a recovery key, refuses a mistyped one, and stores a good one',
    (tester) async {
      final store = MemoryKeyStore();
      var retried = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: radTheme(dark: false),
          home: StartProblemPage(
            error: KeyMissing(wrongKey: false),
            onRetry: () => retried++,
            keyStore: store,
          ),
        ),
      );
      expect(find.text('Your reports are locked'), findsOneWidget);
      final code = recoveryCode(keyA);
      await tester.enterText(
        find.byKey(const Key('recovery-input')),
        code.replaceFirst(code[0], code[0] == 'A' ? 'B' : 'A'),
      );
      await tester.tap(find.byKey(const Key('recovery-unlock')));
      await tester.pump();
      expect(find.textContaining('typing mistake'), findsOneWidget);
      expect(store.saved, isNull);
      await tester.enterText(
        find.byKey(const Key('recovery-input')),
        code.toLowerCase().replaceAll('-', ' '),
      );
      await tester.tap(find.byKey(const Key('recovery-unlock')));
      await tester.pump();
      expect(store.saved, keyA);
      expect(retried, 1);
    },
  );

  testWidgets('a second copy says plainly that the app is already open', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: radTheme(dark: false),
        home: StartProblemPage(error: AlreadyRunning(), onRetry: () {}),
      ),
    );
    expect(find.text('Contrast Vaani is already open'), findsOneWidget);
  });
}
