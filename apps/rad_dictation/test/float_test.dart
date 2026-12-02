import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rad_core/rad_core.dart';
import 'package:rad_dictation/src/float_host.dart';
import 'package:rad_dictation/src/float_page.dart';
import 'package:rad_dictation/src/services.dart';
import 'package:rad_dictation/src/theme.dart';

import 'real_fonts.dart';

class FakeHost implements FloatHost {
  final List<String> typed = [];
  final List<(FloatLayout, bool)> entered = [];
  var left = false;
  var canType = true;
  @override
  Future<void> enter(
    FloatLayout layout, {
    required bool expanded,
    double listHeight = 160,
  }) async => entered.add((layout, expanded));
  @override
  Future<void> leave() async => left = true;
  @override
  Future<bool> type(String text) async {
    if (canType) typed.add(text);
    return canType;
  }

  @override
  Widget dragArea({required Widget child}) => child;
  @override
  String? get targetTitle => 'Other program';
}

class Scripted implements SpeechEngine {
  Scripted(this.name, this.text);
  @override
  final String name;
  final String text;
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) async =>
      text;
}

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
  late FakeHost host;

  Future<void> open(
    WidgetTester tester, {
    required String fast,
    required String recheck,
    Size size = const Size(620, 320),
  }) async {
    dir = Directory.systemTemp.createTempSync('rad_float_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    services = (await tester.runAsync(
      () => AppServices.start(
        keyStore: FixedKeyStore(
          Uint8List.fromList(List.generate(32, (i) => i)),
        ),
        dataDirectory: dir,
        engineLoader: () async =>
            Engines(Scripted('fast', fast), Scripted('re-check', recheck)),
      ),
    ))!;
    host = FakeHost();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: radTheme(dark: true),
        home: FloatPage(
          services: services,
          host: host,
          audioSource: () => MemoryAudioSource(oneSentence()),
        ),
      ),
    );
  }

  Future<void> dictate(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('float-dictate')));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
  }

  testWidgets(
    'a sentence is typed into the other program once, after the re-check',
    (tester) async {
      await open(
        tester,
        fast: 'the lever is normal',
        recheck: 'The liver is normal.',
      );
      expect(host.entered.first, (FloatLayout.pill, false));
      await dictate(tester);
      expect(host.typed, ['The liver is normal. ']);
      await dictate(tester);
      expect(host.typed, ['The liver is normal. ', 'The liver is normal. ']);
      // It is also kept, encrypted, on this computer.
      final id = services.store.list().single;
      expect(
        services.store.load(id).report.text(Section.findings),
        'The liver is normal. The liver is normal.',
      );
    },
  );

  testWidgets(
    'a critical difference shows a count, and the list opens and closes',
    (tester) async {
      await open(
        tester,
        fast: 'calculus in the right kidney',
        recheck: 'Calculus in the left kidney.',
      );
      await dictate(tester);
      expect(host.typed, ['Calculus in the left kidney. ']);
      expect(find.text('1 to check'), findsOneWidget);
      await tester.tap(find.byKey(const Key('float-count')));
      await tester.pump();
      expect(host.entered.last, (FloatLayout.pill, true));
      expect(find.text('could also be "right"'), findsOneWidget);
      await tester.tap(find.text('Seen'));
      await tester.pump();
      expect(find.text('1 to check'), findsNothing);
      expect(host.entered.last, (FloatLayout.pill, false));
    },
  );

  testWidgets('a remembered correction is applied before typing', (
    tester,
  ) async {
    await open(
      tester,
      fast: 'posterior enclave osteophytes',
      recheck: 'Posterior enclave osteophytes.',
    );
    services.corrections.add('enclave', 'endplate');
    await dictate(tester);
    expect(host.typed, ['Posterior endplate osteophytes. ']);
  });

  testWidgets('text that cannot be typed is kept and can be copied', (
    tester,
  ) async {
    await open(
      tester,
      fast: 'the liver is normal',
      recheck: 'The liver is normal.',
    );
    host.canType = false;
    await dictate(tester);
    expect(host.typed, isEmpty);
    expect(tester.state<FloatPageState>(find.byType(FloatPage)).untyped, [
      'The liver is normal.',
    ]);
    expect(find.text('1 to check'), findsOneWidget);
  });

  testWidgets(
    'the layout can be changed and is remembered; closing restores the window',
    (tester) async {
      await open(tester, fast: '', recheck: '', size: const Size(900, 700));
      await tester.tap(find.byKey(const Key('float-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('float-menu-Side panel')));
      await tester.pumpAndSettle();
      expect(host.entered.last, (FloatLayout.side, true));
      expect(
        AppSettings(File('${dir.path}/settings.json')).floatLayout,
        FloatLayout.side,
      );
      await tester.tap(find.byKey(const Key('float-menu')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('float-menu-Back to the full window')),
      );
      await tester.pumpAndSettle();
      expect(host.left, isTrue);
    },
  );

  test('window positions stay on the screen for every layout', () {
    const screen = Rect.fromLTWH(0, 0, 1920, 1040);
    // Full HD, Full HD at 150% scaling, a small laptop, a very small screen, and a second monitor to the right.
    for (final area in const [
      screen,
      Rect.fromLTWH(0, 0, 1280, 680),
      Rect.fromLTWH(0, 0, 1366, 728),
      Rect.fromLTWH(0, 0, 800, 560),
      Rect.fromLTWH(1920, 0, 1600, 860),
    ]) {
      for (final layout in FloatLayout.values) {
        for (final expanded in [false, true]) {
          for (final list in [0.0, 120.0, 5000.0]) {
            final r = floatBounds(
              layout,
              expanded: expanded,
              screen: area,
              listHeight: list,
            );
            expect(
              r.left >= area.left &&
                  r.top >= area.top &&
                  r.right <= area.right &&
                  r.bottom <= area.bottom,
              isTrue,
              reason: '$layout $expanded $list on $area: $r',
            );
          }
        }
      }
    }
    // A long list never takes more than about half the screen.
    expect(
      floatBounds(
        FloatLayout.bar,
        expanded: true,
        screen: screen,
        listHeight: 5000,
      ).height,
      lessThan(screen.height * 0.6),
    );
    expect(
      floatBounds(FloatLayout.strip, expanded: false, screen: screen).width,
      1920,
    );
    expect(
      floatBounds(FloatLayout.side, expanded: false, screen: screen).height,
      1040,
    );
  });

  test('a spot the user dragged the window to is kept, and pulled back onto the screen if needed', () {
    const screen = Rect.fromLTWH(0, 0, 1920, 1040);
    var placement = const FloatPlacement().moved(
      FloatLayout.pill,
      const Offset(400, 300),
    );
    expect(
      floatBounds(
        FloatLayout.pill,
        expanded: false,
        screen: screen,
        placement: placement,
      ).topLeft,
      const Offset(400, 300),
    );
    // The bar was not moved, so it stays where it starts.
    expect(
      floatBounds(
        FloatLayout.bar,
        expanded: false,
        screen: screen,
        placement: placement,
      ),
      floatBounds(FloatLayout.bar, expanded: false, screen: screen),
    );
    // Dragged near the corner, then the list opens or the screen gets smaller: still fully visible.
    placement = placement.moved(FloatLayout.pill, const Offset(1800, 1000));
    for (final area in const [screen, Rect.fromLTWH(0, 0, 1280, 680)]) {
      final r = floatBounds(
        FloatLayout.pill,
        expanded: true,
        screen: area,
        placement: placement,
      );
      expect(
        r.right <= area.right &&
            r.bottom <= area.bottom &&
            r.left >= area.left &&
            r.top >= area.top,
        isTrue,
        reason: '$r on $area',
      );
    }
  });

  test('the side panel and the strip can be fixed to either edge, and the choice survives a restart', () {
    const screen = Rect.fromLTWH(0, 0, 1920, 1040);
    final placement = const FloatPlacement()
        .withEdges(sideOnLeft: true, stripOnTop: true)
        .moved(FloatLayout.bar, const Offset(10, 20));
    expect(
      floatBounds(
        FloatLayout.side,
        expanded: false,
        screen: screen,
        placement: placement,
      ).left,
      0,
    );
    expect(
      floatBounds(
        FloatLayout.strip,
        expanded: false,
        screen: screen,
        placement: placement,
      ).top,
      0,
    );
    final again = FloatPlacement.fromJson(placement.toJson());
    expect(again.sideOnLeft && again.stripOnTop, isTrue);
    expect(again.positions[FloatLayout.bar], const Offset(10, 20));
    expect(FloatPlacement.fromJson('nonsense').positions, isEmpty);
  });

  testWidgets(
    'the pill has a grip to drag it by, and the side panel offers the other edge',
    (tester) async {
      await open(tester, fast: '', recheck: '', size: const Size(900, 700));
      expect(find.byKey(const Key('float-grip')), findsOneWidget);
      await tester.tap(find.byKey(const Key('float-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('float-menu-Side panel')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('float-grip')), findsNothing);
      await tester.tap(find.byKey(const Key('float-menu')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('float-menu-Move to the left edge')),
      );
      await tester.pumpAndSettle();
      expect(services.settings.floatPlacement.sideOnLeft, isTrue);
    },
  );
}
