// Every screen and every floating-window state, at the window sizes and text
// sizes workstations really use, with long and plentiful content. Any part of
// the layout that does not fit is reported (Flutter reports it as an
// "overflowed" error), together with the screen, size and state it was in.
//
// Text is measured with Liberation Sans, which has the same letter widths as
// Arial, so the results match Windows. Without that font the test is skipped,
// because the test font's letters are about twice as wide and every screen
// would seem to overflow.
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
import 'package:rad_dictation/src/mic_page.dart';
import 'package:rad_dictation/src/report_page.dart';
import 'package:rad_dictation/src/services.dart';
import 'package:rad_dictation/src/setup_page.dart';
import 'package:rad_dictation/src/theme.dart';
import 'package:rad_dictation/src/words_page.dart';

import 'real_fonts.dart';

/// Logical window sizes: a small laptop window, full HD at 150% scaling,
/// a common laptop, full HD at 125%, and full HD at 100%.
const _windows = [
  Size(1000, 620),
  Size(1024, 640),
  Size(1280, 680),
  Size(1366, 728),
  Size(1536, 824),
  Size(1920, 1040),
];

/// 1.0, and Windows "Make text bigger" at about 130%.
const _textScales = [1.0, 1.3];

const _longName =
    'Dr Venkataraghavan Subramanian-Krishnamurthy, MD (Radiodiagnosis)';
const _longStudy =
    'Contrast-enhanced CT of the abdomen and pelvis with oral and intravenous contrast, arterial and portal venous phases';

class _Engine implements SpeechEngine {
  _Engine(this.name, this.text);
  @override
  final String name;
  final String text;
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) async =>
      text;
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

// The fast engine and the re-check disagree on several words, including a side
// and a number, so the review list has plenty in it.
const _heard =
    'there is a well defined hypoechoic lesion measuring 18 x 14 mm in the right lobe of liver with intravertebral '
    'extension and enclave osteophytes noted at C4 C5 C5 C6 levels and mild hepatomegaly';
const _better =
    'There is a well defined hyperechoic lesion measuring 18 x 16 mm in the left lobe of liver with intervertebral '
    'extension and endplate osteophytes noted at C4-C5 and C6-C7 levels and mild hepatosplenomegaly.';

class _Host implements FloatHost {
  _Host(this.screen);
  Rect screen;
  Rect bounds = Rect.zero;
  FloatPlacement placement = const FloatPlacement();
  @override
  Future<void> enter(
    FloatLayout layout, {
    required bool expanded,
    double listHeight = 160,
  }) async => bounds = floatBounds(
    layout,
    expanded: expanded,
    screen: screen,
    listHeight: listHeight,
    placement: placement,
  );
  @override
  Future<void> leave() async {}
  @override
  Future<bool> type(String text) async => true;
  @override
  String? get targetTitle =>
      'Report - PACS Workstation 4 - Ultrasound reporting module (Radiology Department, Main Hospital)';
  @override
  Widget dragArea({required Widget child}) => child;
}

void main() {
  final problems = <String>[];
  var checked = 0;

  setUpAll(() async {
    if (haveRealFonts) await loadRealFonts();
  });

  tearDownAll(() {
    // ignore: avoid_print
    print('LAYOUT CHECK: $checked combinations, ${problems.length} problems');
    for (final p in problems.toSet()) {
      // ignore: avoid_print
      print('  $p');
    }
  });

  late Directory dir;
  late AppServices services;

  Future<void> start(WidgetTester tester) async {
    final d = dir = Directory.systemTemp.createTempSync('rad_stress');
    addTearDown(() => d.deleteSync(recursive: true));
    services = (await tester.runAsync(
      () => AppServices.start(
        keyStore: FixedKeyStore(
          Uint8List.fromList(List.generate(32, (i) => i)),
        ),
        dataDirectory: dir,
        engineLoader: () async =>
            Engines(_Engine('fast', _heard), _Engine('re-check', _better)),
      ),
    ))!;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// Renders [page] at every window size, text size and colour scheme, and
  /// records each layout that does not fit.
  Future<void> sweep(
    WidgetTester tester,
    String name,
    Widget Function() page, {
    List<Size> sizes = _windows,
    Future<void> Function()? prepare,
    String? keep,
  }) async {
    for (final size in sizes) {
      for (final scale in _textScales) {
        for (final dark in [false, true]) {
          tester.view.physicalSize = size;
          final errors = <String>[];
          final previous = FlutterError.onError;
          FlutterError.onError = (d) =>
              errors.add(d.exceptionAsString().split('\n').first);
          try {
            await tester.pumpWidget(
              MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: radTheme(dark: dark),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                // A new screen for each name; the same screen across sizes and schemes.
                home: KeyedSubtree(key: ValueKey(keep ?? name), child: page()),
              ),
            );
            await tester.pump(const Duration(milliseconds: 300));
            if (prepare != null) await prepare();
            await tester.pump(const Duration(milliseconds: 300));
          } finally {
            FlutterError.onError = previous;
          }
          checked++;
          for (final e in errors) {
            problems.add(
              '$name  ${size.width.toInt()}x${size.height.toInt()}  text ${(scale * 100).round()}%  ${dark ? 'dark' : 'light'}:  $e',
            );
          }
        }
      }
    }
  }

  testWidgets('home, with many reports and long study names', (tester) async {
    await start(tester);
    for (var i = 0; i < 30; i++) {
      final r = services.store.create(
        'r-20261202-${(100000 + i).toString().padLeft(6, '0')}',
      );
      r.append(
        Section.technique,
        i.isEven ? '$_longStudy was performed.' : 'USG abdomen.',
        source: Source.template,
      );
      r.append(Section.findings, '$_better ' * 2, source: Source.voice);
      if (i % 3 == 0) r.sign(_longName);
    }
    await sweep(tester, 'Home', () => HomePage(services: services));
  }, skip: !haveRealFonts);

  testWidgets('report, while being dictated, with words to check', (
    tester,
  ) async {
    await start(tester);
    final report = services.store.create('r-20261202-090000');
    report.append(Section.technique, '$_longStudy.', source: Source.template);
    for (final w in [
      'hepatosplenomegaly',
      'cholecystolithiasis',
      'hydroureteronephrosis',
      'angiomyolipoma',
      'pericholecystic',
      'periportal',
    ]) {
      report.append(Section.findings, '$w ', source: Source.keyboard);
    }
    final page = ReportPage(
      services: services,
      reportId: 'r-20261202-090000',
      audioSource: () => MemoryAudioSource(_sentence()),
    );
    tester.view.physicalSize = const Size(1920, 1040);
    await tester.pumpWidget(
      MaterialApp(theme: radTheme(dark: false), home: page),
    );
    await tester.tap(find.byKey(const Key('dictate')));
    for (var i = 0; i < 24; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    await sweep(tester, 'Report (dictated, words to check)', () => page);
  }, skip: !haveRealFonts);

  testWidgets('report, signed by a long name, with the sign dialog open', (
    tester,
  ) async {
    await start(tester);
    final report = services.store.create('r-20261202-091000');
    report.append(Section.findings, _better, source: Source.voice);
    report.append(
      Section.impression,
      'Hyperechoic lesion in the left lobe of liver, likely haemangioma.',
      source: Source.voice,
    );
    report.sign(_longName);
    await sweep(
      tester,
      'Report (signed)',
      () => ReportPage(services: services, reportId: 'r-20261202-091000'),
    );
    final draft = services.store.create('r-20261202-092000');
    draft.append(
      Section.findings,
      'Calculus in the right kidney.',
      source: Source.voice,
    );
    draft.append(
      Section.impression,
      'Left renal calculus.',
      source: Source.voice,
    );
    await sweep(
      tester,
      'Sign dialog',
      () => ReportPage(services: services, reportId: 'r-20261202-092000'),
      prepare: () async {
        await tester.tap(find.byKey(const Key('sign')));
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
  }, skip: !haveRealFonts);

  testWidgets('speech models, microphone, my words', (tester) async {
    await start(tester);
    for (final w in [
      'hydroureteronephrosis',
      'cholangiocarcinoma',
      'pseudopseudohypoparathyroidism-like',
      'thecal',
    ]) {
      services.words.add(w);
    }
    services.corrections.add('milder sites', 'mild ascites');
    services.corrections.add('hydrourator onephrosis', 'hydroureteronephrosis');
    await sweep(tester, 'Speech models', () => SetupPage(services: services));
    await sweep(tester, 'Microphone', () => MicPage(services: services));
    await sweep(tester, 'My words', () => WordsPage(services: services));
    await sweep(
      tester,
      'My words: corrections',
      () => WordsPage(services: services),
      prepare: () async {
        await tester.tap(find.textContaining('Corrections'));
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
  }, skip: !haveRealFonts);

  testWidgets('floating window: every layout and state, at its real window size', (
    tester,
  ) async {
    for (final screenSize in const [
      Size(1366, 728),
      Size(1920, 1040),
      Size(1280, 680),
    ]) {
      await start(tester);
      final host = _Host(Offset.zero & screenSize);
      for (final layout in FloatLayout.values) {
        services.settings.floatLayout = layout;
        tester.view.physicalSize = screenSize;
        final page = FloatPage(
          services: services,
          host: host,
          audioSource: () => MemoryAudioSource(_sentence()),
        );
        await tester.pumpWidget(
          MaterialApp(theme: radTheme(dark: true), home: page),
        );
        await tester.pump();
        // Each state below is checked at the size the window takes for it.
        Future<void> state(String label, [Future<void> Function()? act]) async {
          if (act != null) await act();
          await tester.pump(const Duration(milliseconds: 200));
          final size = host.bounds.size;
          await sweep(
            tester,
            'Floating ${layout.label}: $label (screen ${screenSize.width.toInt()})',
            () => page,
            sizes: [size],
            keep: 'float-${layout.name}-${screenSize.width}',
          );
          // Nothing may pop up from a window this small: it would be cut off at the window's edge.
          for (final t in [
            Tooltip,
            PopupMenuButton,
            DropdownButton,
            AlertDialog,
            SnackBar,
          ]) {
            final n = find
                .byWidgetPredicate(
                  (w) => w.runtimeType.toString().startsWith(t.toString()),
                )
                .evaluate()
                .length;
            if (n > 0) {
              problems.add(
                'Floating ${layout.label}: $label: $n ${t.toString()} would be cut off by the small window',
              );
            }
          }
          // The window must also fit on the screen.
          if (!(Offset.zero & screenSize)
                  .inflate(0.5)
                  .contains(host.bounds.topLeft) ||
              host.bounds.right > screenSize.width + 0.5 ||
              host.bounds.bottom > screenSize.height + 0.5) {
            problems.add(
              'Floating ${layout.label}: $label: window ${host.bounds} is off a ${screenSize.width.toInt()}x${screenSize.height.toInt()} screen',
            );
          }
          tester.view.physicalSize = screenSize;
        }

        await state('ready');
        await state(
          'menu open',
          () async => tester.tap(find.byKey(const Key('float-menu'))),
        );
        await tester.tap(find.byKey(const Key('float-menu')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('float-dictate')));
        for (var i = 0; i < 24; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
        await state('after dictation');
        if (layout != FloatLayout.side) {
          await state(
            'words to check open',
            () async => tester.tap(find.byKey(const Key('float-count'))),
          );
        }
      }
    }
  }, skip: !haveRealFonts);
}
