import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rad_core/rad_core.dart';
import 'package:rad_dictation/src/home_page.dart';
import 'package:rad_dictation/src/report_page.dart';
import 'package:rad_dictation/src/services.dart';
import 'package:rad_dictation/src/theme.dart';

import 'real_fonts.dart';

class ScriptedEngine implements SpeechEngine {
  ScriptedEngine(this.name, this.text);
  @override
  final String name;
  final String text;
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) async =>
      text;
}

// A tone stands in for speech, near-silence for the pause that ends the sentence.
Float32List oneSentence() {
  final out = <double>[];
  final rng = math.Random(1);
  void add(int ms, bool speech) {
    for (var i = 0; i < sampleRate * ms ~/ 1000; i++) {
      out.add(
        speech
            ? 0.2 * math.sin(2 * math.pi * 220 * i / sampleRate)
            : (rng.nextDouble() - 0.5) * 0.002,
      );
    }
  }

  add(300, false);
  add(1500, true);
  add(2600, false);
  return Float32List.fromList(out);
}

void main() {
  setUpAll(() async {
    if (haveRealFonts) await loadRealFonts();
  });
  late Directory dir;
  late AppServices services;
  final key = Uint8List.fromList(List.generate(32, (i) => i));

  Future<void> start(
    WidgetTester tester, {
    String fast = '',
    String recheck = '',
  }) async {
    dir = Directory.systemTemp.createTempSync('rad_app_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    services = (await tester.runAsync(
      () => AppServices.start(
        keyStore: FixedKeyStore(key),
        dataDirectory: dir,
        engineLoader: () async => Engines(
          ScriptedEngine('fast', fast),
          ScriptedEngine('re-check', recheck),
        ),
      ),
    ))!;
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> openReport(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: radTheme(dark: true),
        home: ReportPage(
          services: services,
          reportId: 'r-test',
          create: true,
          audioSource: () => MemoryAudioSource(oneSentence()),
        ),
      ),
    );
  }

  Future<void> dictate(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('dictate')));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
  }

  String field(WidgetTester tester, String section) => tester
      .widget<TextField>(find.byKey(Key('section-$section')))
      .controller!
      .text;

  testWidgets(
    'the home page lists each study with its status, and can be searched and filtered',
    (tester) async {
      await start(tester);
      final a = services.store.create('r-20261201-101502');
      a.append(
        Section.technique,
        'Non-contrast CT of the brain was performed.',
        source: Source.template,
      );
      a.append(Section.findings, 'No acute haemorrhage.', source: Source.voice);
      a.sign('Dr Test');
      final b = services.store.create('r-20261201-111502');
      b.append(
        Section.findings,
        'Liver is enlarged. Spleen is normal.',
        source: Source.voice,
      );
      services.store.create('r-20261201-121502');
      await tester.pumpWidget(
        MaterialApp(
          theme: radTheme(dark: false),
          home: HomePage(services: services),
        ),
      );
      expect(
        find.textContaining('speech models are not installed'),
        findsOneWidget,
      );
      // The study comes from the technique (or the first sentence of the findings), never the file name.
      expect(find.text('Non-contrast CT of the brain'), findsOneWidget);
      expect(find.text('Liver is enlarged'), findsOneWidget);
      expect(find.text('Empty report'), findsOneWidget);
      expect(find.textContaining('r-2026'), findsNothing);
      expect(find.text('Signed · Dr Test'), findsOneWidget);
      expect(find.text('Draft'), findsNWidgets(2));
      expect(find.text('3 in all, 2 not signed'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('search')), 'spleen');
      await tester.pump();
      expect(find.text('Liver is enlarged'), findsOneWidget);
      expect(find.text('Non-contrast CT of the brain'), findsNothing);
      await tester.enterText(find.byKey(const Key('search')), '');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Signed').last);
      await tester.pumpAndSettle();
      expect(find.text('Non-contrast CT of the brain'), findsOneWidget);
      expect(find.text('Liver is enlarged'), findsNothing);
    },
  );

  test('times in the list read naturally', () {
    final now = DateTime(2026, 12, 2, 15, 0);
    expect(HomePageTimes.when(DateTime(2026, 12, 2, 9, 5), now), '09:05');
    expect(
      HomePageTimes.when(DateTime(2026, 12, 1, 18, 30), now),
      'Yesterday 18:30',
    );
    expect(
      HomePageTimes.when(DateTime(2026, 11, 20, 8, 0), now),
      '20 Nov 08:00',
    );
    expect(
      HomePageTimes.when(DateTime(2025, 11, 20, 8, 0), now),
      '20 Nov 2025 08:00',
    );
  });

  testWidgets('typed text is saved encrypted and comes back after a restart', (
    tester,
  ) async {
    await start(tester);
    await openReport(tester);
    await tester.enterText(
      find.byKey(const Key('section-findings')),
      'Liver is normal.',
    );
    await tester.enterText(
      find.byKey(const Key('section-findings')),
      'Liver is enlarged.',
    );
    await tester.pump();
    final file = File('${dir.path}/reports/r-test.journal.jsonl');
    expect(file.readAsStringSync().contains('Liver'), isFalse);
    final again = ReportStore(
      Directory('${dir.path}/reports'),
      cipher: AesGcmLineCipher(key),
    ).load('r-test').report;
    expect(again.text(Section.findings), 'Liver is enlarged.');
  });

  testWidgets(
    'dictation writes the re-checked sentence and lists a critical difference',
    (tester) async {
      await start(
        tester,
        fast: 'calculus in the right kidney',
        recheck: 'Calculus in the left kidney.',
      );
      await openReport(tester);
      await dictate(tester);
      expect(field(tester, 'findings'), 'Calculus in the left kidney.');
      expect(find.text('1 to check'), findsOneWidget);
      expect(find.text('SIDE, NUMBER OR NEGATION'), findsOneWidget);
      expect(find.text('The other engine heard "right".'), findsOneWidget);
      // The doubtful word is marked in the report text itself.
      final controller =
          tester
                  .widget<TextField>(find.byKey(const Key('section-findings')))
                  .controller!
              as MarkedTextController;
      expect(controller.marks.single.kind, 'critical');
      expect(
        controller.text.substring(
          controller.marks.single.start,
          controller.marks.single.end,
        ),
        'left',
      );
      await tester.tap(find.text('Correct as written'));
      await tester.pump();
      expect(find.text('nothing to check'), findsOneWidget);
      expect(controller.marks, isEmpty);
    },
  );

  testWidgets(
    'dictation goes into the chosen section and a second recording carries on',
    (tester) async {
      await start(tester, fast: 'no fracture', recheck: 'No fracture.');
      await openReport(tester);
      await tester.tap(find.byKey(const Key('target-impression')));
      await tester.pump();
      await dictate(tester);
      await dictate(tester);
      expect(field(tester, 'impression'), 'No fracture. No fracture.');
      expect(field(tester, 'findings'), '');
    },
  );

  testWidgets('a template can be inserted and undone', (tester) async {
    await start(tester);
    await openReport(tester);
    await tester.tap(find.byKey(const Key('template-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chest X-ray PA'));
    await tester.pumpAndSettle();
    expect(field(tester, 'findings'), contains('Both lung fields are clear.'));
    expect(field(tester, 'impression'), 'No significant abnormality is seen.');
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(field(tester, 'impression'), '');
  });

  testWidgets('the checks flag a side mismatch, and signing locks the report', (
    tester,
  ) async {
    await start(tester);
    await openReport(tester);
    await tester.enterText(
      find.byKey(const Key('section-findings')),
      'A calculus measuring 8 mm is seen in the right kidney. Left kidney is normal.',
    );
    await tester.enterText(
      find.byKey(const Key('section-impression')),
      'Left renal calculus.',
    );
    await tester.tap(find.byKey(const Key('sign')));
    await tester.pumpAndSettle();
    expect(find.textContaining('report checks raised'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('signer')), 'Dr Test');
    await tester.tap(find.text('Sign anyway'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Signed · Dr Test'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('section-findings')))
          .readOnly,
      isTrue,
    );
  });

  testWidgets('"Use the other" swaps in the other engine\'s word', (
    tester,
  ) async {
    await start(
      tester,
      fast: 'calculus in the right kidney',
      recheck: 'Calculus in the left kidney.',
    );
    await openReport(tester);
    await dictate(tester);
    await tester.tap(find.text('Use the other'));
    await tester.pump();
    expect(field(tester, 'findings'), 'Calculus in the right kidney.');
    expect(find.text('nothing to check'), findsOneWidget);
  });

  testWidgets(
    'a typed correction is offered, remembered, and applied to later dictation',
    (tester) async {
      await start(
        tester,
        fast: 'posterior enclave osteophytes',
        recheck: 'Posterior enclave osteophytes.',
      );
      await openReport(tester);
      await dictate(tester);
      expect(field(tester, 'findings'), 'Posterior enclave osteophytes.');
      await tester.enterText(
        find.byKey(const Key('section-findings')),
        'Posterior endplate osteophytes.',
      );
      tester.state<ReportPageState>(find.byType(ReportPage)).endTypingBurst();
      await tester.pump();
      expect(find.text('"enclave" → "endplate"'), findsOneWidget);
      await tester.tap(find.byKey(const Key('always-correct')));
      await tester.pump();
      expect(services.corrections.all, [
        const Correction('enclave', 'endplate'),
      ]);
      // The same mishearing again is now corrected without asking.
      await dictate(tester);
      expect(
        field(tester, 'findings'),
        'Posterior endplate osteophytes. Posterior endplate osteophytes.',
      );
      await tester.pump(
        const Duration(seconds: 5),
      ); // let the confirmation message go
    },
  );

  testWidgets(
    'a correction of a side is offered for information only and never remembered',
    (tester) async {
      await start(tester);
      await openReport(tester);
      await tester.enterText(
        find.byKey(const Key('section-findings')),
        'Calculus in the right kidney.',
      );
      tester.state<ReportPageState>(find.byType(ReportPage)).endTypingBurst();
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('section-findings')),
        'Calculus in the left kidney.',
      );
      tester.state<ReportPageState>(find.byType(ReportPage)).endTypingBurst();
      await tester.pump();
      expect(find.byKey(const Key('correction-offer')), findsOneWidget);
      expect(find.byKey(const Key('always-correct')), findsNothing);
      expect(
        find.textContaining('never corrected automatically'),
        findsOneWidget,
      );
    },
  );

  testWidgets('dictating with a word selected replaces that word', (
    tester,
  ) async {
    await start(tester, fast: 'endplate', recheck: 'Endplate.');
    await openReport(tester);
    await tester.enterText(
      find.byKey(const Key('section-findings')),
      'Posterior enclave osteophytes are seen.',
    );
    await tester.tap(find.byKey(const Key('section-findings')));
    await tester.pump();
    final controller = tester
        .widget<TextField>(find.byKey(const Key('section-findings')))
        .controller!;
    controller.selection = const TextSelection(
      baseOffset: 10,
      extentOffset: 17,
    ); // "enclave"
    await tester.pump();
    await dictate(tester);
    expect(
      field(tester, 'findings'),
      'Posterior endplate osteophytes are seen.',
    );
    expect(find.text('"enclave" → "endplate"'), findsOneWidget);
  });

  testWidgets(
    'the screen can be switched between dark and light, and the choice is kept',
    (tester) async {
      await start(tester);
      await openReport(tester);
      expect(services.settings.dark.value, isTrue);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Light screen'));
      await tester.pumpAndSettle();
      expect(services.settings.dark.value, isFalse);
      expect(
        AppSettings(File('${dir.path}/settings.json')).dark.value,
        isFalse,
      );
    },
  );

  testWidgets(
    'on a narrow window the home screen still fits, with its links in a menu',
    (tester) async {
      await start(tester);
      tester.view.physicalSize = const Size(1024, 700);
      await tester.pumpWidget(
        MaterialApp(
          theme: radTheme(dark: false),
          home: HomePage(services: services),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('open-mic')), findsNothing);
      await tester.tap(find.byKey(const Key('more')));
      await tester.pumpAndSettle();
      expect(find.text('Microphone'), findsOneWidget);
    },
  );
}
