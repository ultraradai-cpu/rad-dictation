import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rad_core/rad_core.dart';
import 'package:rad_dictation/src/home_page.dart';
import 'package:rad_dictation/src/report_page.dart';
import 'package:rad_dictation/src/services.dart';

class ScriptedEngine implements SpeechEngine {
  ScriptedEngine(this.name, this.text);
  @override
  final String name;
  final String text;
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) async => text;
}

// A tone stands in for speech, near-silence for the pause that ends the sentence.
Float32List oneSentence() {
  final out = <double>[];
  final rng = math.Random(1);
  void add(int ms, bool speech) {
    for (var i = 0; i < sampleRate * ms ~/ 1000; i++) {
      out.add(speech ? 0.2 * math.sin(2 * math.pi * 220 * i / sampleRate) : (rng.nextDouble() - 0.5) * 0.002);
    }
  }

  add(300, false);
  add(1500, true);
  add(2600, false);
  return Float32List.fromList(out);
}

void main() {
  late Directory dir;
  late AppServices services;
  final key = Uint8List.fromList(List.generate(32, (i) => i));

  Future<void> start(WidgetTester tester, {String fast = '', String recheck = ''}) async {
    dir = Directory.systemTemp.createTempSync('rad_app_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    services = (await tester.runAsync(() => AppServices.start(
          keyStore: FixedKeyStore(key),
          dataDirectory: dir,
          engineLoader: () async => Engines(ScriptedEngine('fast', fast), ScriptedEngine('re-check', recheck)),
        )))!;
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> openReport(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ReportPage(services: services, reportId: 'r-test', create: true, audioSource: () => MemoryAudioSource(oneSentence())),
    ));
  }

  Future<void> dictate(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('dictate')));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  String field(WidgetTester tester, String section) => tester.widget<TextField>(find.byKey(Key('section-$section'))).controller!.text;

  testWidgets('the home page lists reports and says when models are missing', (tester) async {
    await start(tester);
    services.store.create('r-20261201-101502');
    await tester.pumpWidget(MaterialApp(home: HomePage(services: services)));
    expect(find.text('1 Dec 2026, 10:15'), findsOneWidget);
    expect(find.textContaining('speech models are not installed'), findsOneWidget);
  });

  testWidgets('typed text is saved encrypted and comes back after a restart', (tester) async {
    await start(tester);
    await openReport(tester);
    await tester.enterText(find.byKey(const Key('section-findings')), 'Liver is normal.');
    await tester.enterText(find.byKey(const Key('section-findings')), 'Liver is enlarged.');
    await tester.pump();
    final file = File('${dir.path}/reports/r-test.journal.jsonl');
    expect(file.readAsStringSync().contains('Liver'), isFalse);
    final again = ReportStore(Directory('${dir.path}/reports'), cipher: AesGcmLineCipher(key)).load('r-test').report;
    expect(again.text(Section.findings), 'Liver is enlarged.');
  });

  testWidgets('dictation writes the re-checked sentence and lists a critical difference', (tester) async {
    await start(tester, fast: 'calculus in the right kidney', recheck: 'Calculus in the left kidney.');
    await openReport(tester);
    await dictate(tester);
    expect(field(tester, 'findings'), 'Calculus in the left kidney.');
    expect(find.text('To look at: 1'), findsOneWidget);
    expect(find.textContaining('CHECK'), findsOneWidget);
    await tester.tap(find.text('Looked at'));
    await tester.pump();
    expect(find.text('To look at: nothing'), findsOneWidget);
  });

  testWidgets('dictation goes into the chosen section and a second recording carries on', (tester) async {
    await start(tester, fast: 'no fracture', recheck: 'No fracture.');
    await openReport(tester);
    await tester.tap(find.widgetWithText(SegmentedButton<Section>, 'Impression'));
    await tester.tap(find.text('Impression').last);
    await tester.pump();
    await dictate(tester);
    await dictate(tester);
    expect(field(tester, 'impression'), 'No fracture. No fracture.');
    expect(field(tester, 'findings'), '');
  });

  testWidgets('a template can be inserted and undone', (tester) async {
    await start(tester);
    await openReport(tester);
    await tester.tap(find.byTooltip('Insert a template'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('X-ray: Chest X-ray PA, normal'));
    await tester.pumpAndSettle();
    expect(field(tester, 'findings'), contains('Both lung fields are clear.'));
    expect(field(tester, 'impression'), 'No significant abnormality is seen.');
    await tester.tap(find.byTooltip('Undo'));
    await tester.pump();
    expect(field(tester, 'impression'), '');
  });

  testWidgets('the checks flag a side mismatch, and signing locks the report', (tester) async {
    await start(tester);
    await openReport(tester);
    await tester.enterText(find.byKey(const Key('section-findings')), 'A calculus measuring 8 mm is seen in the right kidney. Left kidney is normal.');
    await tester.enterText(find.byKey(const Key('section-impression')), 'Left renal calculus.');
    await tester.tap(find.text('Check'));
    await tester.pump();
    expect(find.textContaining('checks found nothing'), findsNothing);
    await tester.tap(find.byKey(const Key('sign')));
    await tester.pumpAndSettle();
    expect(find.textContaining('report checks raised'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('signer')), 'Dr Test');
    await tester.tap(find.text('Sign anyway'));
    await tester.pumpAndSettle();
    expect(find.textContaining('signed by Dr Test'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('section-findings'))).readOnly, isTrue);
  });
}
