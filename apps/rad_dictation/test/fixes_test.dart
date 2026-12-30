// Tests for the fixes made after the full audit (docs/audit.md, "Fixed after
// the audit"): signing name and PIN, deleting drafts, clipboard clearing,
// report checks in the floating window, search by date, and reading a long
// report list in batches.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rad_core/rad_core.dart';
import 'package:rad_dictation/src/float_host.dart';
import 'package:rad_dictation/src/float_page.dart';
import 'package:rad_dictation/src/home_page.dart';
import 'package:rad_dictation/src/report_page.dart';
import 'package:rad_dictation/src/services.dart';
import 'package:rad_dictation/src/theme.dart';
import 'package:rad_dictation/src/ui.dart';
import 'package:rad_dictation/src/words_page.dart';

import 'real_fonts.dart';

class _Engine implements SpeechEngine {
  _Engine(this.name, this.text);
  @override
  final String name;
  final String text;
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) async =>
      text;
}

class _Broken implements SpeechEngine {
  @override
  String get name => 'broken';
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) async =>
      throw StateError('engine crashed');
}

class _Host implements FloatHost {
  final typed = <String>[];
  @override
  Future<void> enter(
    FloatLayout layout, {
    required bool expanded,
    double listHeight = 160,
  }) async {}
  @override
  Future<void> leave() async {}
  @override
  Future<bool> type(String text) async {
    typed.add(text);
    return true;
  }

  @override
  String? get targetTitle => null;
  @override
  Widget dragArea({required Widget child}) => child;
}

Float32List _sentence() {
  final out = <double>[];
  final r = math.Random(1);
  void add(int ms, bool speech) {
    for (var i = 0; i < sampleRate * ms ~/ 1000; i++) {
      out.add(
        speech
            ? 0.2 * math.sin(2 * math.pi * 220 * i / sampleRate)
            : (r.nextDouble() - 0.5) * 0.002,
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

  late AppServices services;
  Future<void> start(
    WidgetTester tester, {
    String fast = '',
    String recheck = '',
    bool brokenCheck = false,
  }) async {
    final dir = Directory.systemTemp.createTempSync('rad_fixes');
    services = (await tester.runAsync(
      () => AppServices.start(
        keyStore: FixedKeyStore(
          Uint8List.fromList(List.generate(32, (i) => i)),
        ),
        dataDirectory: dir,
        engineLoader: () async =>
            Engines(brokenCheck ? _Broken() : _Engine('fast', fast), _Engine('re-check', recheck)),
      ),
    ))!;
    addTearDown(() {
      services.close();
      dir.deleteSync(recursive: true);
    });
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget app(Widget home) =>
      MaterialApp(theme: radTheme(dark: false), home: home);

  testWidgets('the PIN is stored only as a hash, and a wrong PIN is refused', (
    tester,
  ) async {
    await start(tester);
    services.settings.setPin('4821');
    expect(services.settings.checkPin('4821'), isTrue);
    expect(services.settings.checkPin('4822'), isFalse);
    expect(
      File('${services.dataDirectory.path}/settings.json')
          .readAsStringSync()
          .contains('4821'),
      isFalse,
    );
    expect(() => services.settings.setPin('12'), throwsFormatException);
    services.settings.setPin(null);
    expect(services.settings.hasPin, isFalse);
  });

  testWidgets(
    'signing remembers the name, and with a PIN a wrong PIN does not sign',
    (tester) async {
      await start(tester);
      services.store
          .create('r-20261203-090000')
          .append(Section.findings, 'No fracture.', source: Source.keyboard);
      await tester.pumpWidget(
        app(ReportPage(services: services, reportId: 'r-20261203-090000')),
      );
      await tester.tap(find.byKey(const Key('sign')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('signer')), 'Dr Test');
      await tester.tap(find.text('Sign'));
      await tester.pumpAndSettle();
      expect(services.settings.signerName, 'Dr Test');
      expect(
        services.store.load('r-20261203-090000').report.signedBy,
        'Dr Test',
      );

      services.settings.setPin('4821');
      services.store
          .create('r-20261203-091000')
          .append(Section.findings, 'No fracture.', source: Source.keyboard);
      await tester.pumpWidget(
        app(
          ReportPage(
            key: const Key('second'),
            services: services,
            reportId: 'r-20261203-091000',
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('sign')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('signer')))
            .controller!
            .text,
        'Dr Test',
      );
      await tester.enterText(find.byKey(const Key('sign-pin')), '0000');
      await tester.tap(find.text('Sign'));
      await tester.pumpAndSettle();
      expect(find.text('That PIN is not right.'), findsOneWidget);
      expect(services.store.load('r-20261203-091000').report.isSigned, isFalse);
      await tester.enterText(find.byKey(const Key('sign-pin')), '4821');
      await tester.tap(find.text('Sign'));
      await tester.pumpAndSettle();
      expect(
        services.store.load('r-20261203-091000').report.signedBy,
        'Dr Test',
      );
    },
  );

  testWidgets(
    'a draft can be deleted after confirming; a signed report cannot',
    (tester) async {
      await start(tester);
      services.store
          .create('r-20261203-092000')
          .append(Section.findings, 'Draft text.', source: Source.keyboard);
      final signed = services.store.create('r-20261203-093000')
        ..append(Section.findings, 'Final.', source: Source.keyboard);
      signed.sign('Dr Test');
      expect(() => services.deleteDraft('r-20261203-093000'), throwsStateError);
      await tester.pumpWidget(
        app(
          Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) =>
                  ReportPage(services: services, reportId: 'r-20261203-092000'),
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-delete')));
      await tester.pumpAndSettle();
      expect(services.store.exists('r-20261203-092000'), isFalse);
      expect(services.store.exists('r-20261203-093000'), isTrue);
    },
  );

  testWidgets(
    'copied text is cleared from the clipboard after a while, unless something else was copied',
    (tester) async {
      String? board;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            board = (call.arguments as Map)['text'] as String?;
          }
          if (call.method == 'Clipboard.getData') return {'text': board};
          return null;
        },
      );
      await copyForAWhile('Report text', keepFor: const Duration(seconds: 5));
      expect(board, 'Report text');
      await tester.pump(const Duration(seconds: 6));
      expect(board, '');
      await copyForAWhile('Report text', keepFor: const Duration(seconds: 5));
      board = 'something the user copied later';
      await tester.pump(const Duration(seconds: 6));
      expect(board, 'something the user copied later');
    },
  );

  testWidgets('text typed from the floating window is checked like a report', (
    tester,
  ) async {
    const said =
        'A calculus measuring 8 mm is seen in the right kidney. Left kidney is normal. Impression: left renal calculus.';
    await start(tester, fast: said, recheck: said);
    final host = _Host();
    await tester.pumpWidget(
      app(
        FloatPage(
          services: services,
          host: host,
          audioSource: () => MemoryAudioSource(_sentence()),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('float-dictate')));
    for (var i = 0; i < 24; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(host.typed, isNotEmpty);
    expect(find.byKey(const Key('float-count')), findsOneWidget);
    await tester.tap(find.byKey(const Key('float-count')));
    await tester.pump();
    expect(find.text('Check'), findsWidgets);
  });

  testWidgets('reports can be found by date, and a long list is read in batches', (
    tester,
  ) async {
    await start(tester);
    for (var i = 0; i < 400; i++) {
      services.store
          .create('r-20261203-${(100000 + i).toString()}')
          .append(Section.findings, 'Report $i.', source: Source.keyboard);
    }
    await tester.pumpWidget(app(HomePage(services: services)));
    // The newest reports show at once; the rest arrive in the following frames.
    expect(find.textContaining('150 in all'), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.textContaining('400 in all'), findsOneWidget);
    expect(find.text('Reading older reports...'), findsNothing);
    final now = DateTime.now();
    final today =
        '${now.day.toString().padLeft(2, '0')}-${now.month.toString().padLeft(2, '0')}-${now.year}';
    await tester.enterText(find.byKey(const Key('search')), today);
    await tester.pump();
    expect(find.text('No report matches.'), findsNothing);
    await tester.enterText(find.byKey(const Key('search')), '01-01-1999');
    await tester.pump();
    expect(find.text('No report matches.'), findsOneWidget);
  });

  testWidgets('a failed second check is reported, not shown as a clean sentence', (tester) async {
    await start(tester, recheck: 'The liver is normal.', brokenCheck: true);
    final host = _Host();
    await tester.pumpWidget(
      app(FloatPage(services: services, host: host, audioSource: () => MemoryAudioSource(_sentence()))),
    );
    await tester.tap(find.byKey(const Key('float-dictate')));
    for (var i = 0; i < 24; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(host.typed.join(), contains('liver is normal'));
    expect(find.byKey(const Key('float-count')), findsOneWidget);
    await tester.tap(find.byKey(const Key('float-count')));
    await tester.pump();
    expect(find.textContaining('The second check failed for 1 sentence'), findsOneWidget);
  });

  testWidgets('macros: starters from the normal templates, and "macro ..." typed as its text', (tester) async {
    await start(tester, fast: 'Macro normal USG KUB.', recheck: 'Macro normal USG KUB.');
    await tester.pumpWidget(app(WordsPage(services: services)));
    await tester.tap(find.textContaining('Macros'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('macro-starters')));
    await tester.pump();
    expect(services.macros.all.length, 11);
    expect(find.text('normal usg kub'), findsOneWidget);
    final host = _Host();
    await tester.pumpWidget(app(FloatPage(services: services, host: host, audioSource: () => MemoryAudioSource(_sentence()))));
    await tester.tap(find.byKey(const Key('float-dictate')));
    for (var i = 0; i < 24; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    final kub = services.templates.firstWhere((t) => t.name.startsWith('USG KUB')).text[Section.findings]!;
    expect(host.typed.join(' '), contains(kub.split('\n').first));
    expect(host.typed.join(' ').toLowerCase(), isNot(contains('macro')));
  });

  testWidgets('a macro can be picked from the report screen and goes into the chosen section', (tester) async {
    await start(tester);
    services.macros.add('normal liver', 'Liver is normal in size and echotexture.');
    services.store.create('r-20261230-090000');
    await tester.pumpWidget(app(ReportPage(services: services, reportId: 'r-20261230-090000')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('target-impression')));
    await tester.pump();
    // The macro is also offered for one click in the side panel; this uses the menu.
    await tester.tap(find.byKey(const Key('macro-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('normal liver').last);
    await tester.pumpAndSettle();
    expect(services.store.load('r-20261230-090000').report.text(Section.impression), contains('Liver is normal in size and echotexture.'));
    expect(find.text('Draft'), findsOneWidget);
  });

  testWidgets('a report can be started from a template on the home screen, and macros insert in one click', (tester) async {
    await start(tester);
    services.macros.add('no free fluid', 'No free fluid is seen.');
    await tester.pumpWidget(app(HomePage(services: services)));
    await tester.pump();
    await tester.tap(find.byKey(const Key('start-usg-abdomen-pelvis')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Liver is normal in size'), findsWidgets);
    await tester.tap(find.byKey(const Key('target-impression')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('quick-macro-no free fluid')));
    await tester.pump();
    final id = services.store.list().single;
    expect(services.store.load(id).report.text(Section.impression), contains('No free fluid is seen.'));
  });
}
