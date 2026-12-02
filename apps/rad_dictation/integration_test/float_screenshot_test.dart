// Pictures of the floating window in each layout at its real size, placed on
// a stand-in for a 1920x1080 workstation screen. Run under xvfb:
//
//   xvfb-run -a -s "-screen 0 1920x1080x24" flutter test integration_test/float_screenshot_test.dart -d linux --dart-define=OUT=<folder>
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rad_core/rad_core.dart';
import 'package:rad_dictation/src/float_host.dart';
import 'package:rad_dictation/src/float_page.dart';
import 'package:rad_dictation/src/services.dart';
import 'package:rad_dictation/src/theme.dart';
import 'package:window_manager/window_manager.dart';

const out = String.fromEnvironment('OUT');
const screenW = int.fromEnvironment('W', defaultValue: 1920), screenH = int.fromEnvironment('H', defaultValue: 1080);
const dark = bool.fromEnvironment('DARK', defaultValue: true);
final screen = Rect.fromLTWH(0, 0, screenW.toDouble(), screenH.toDouble());

/// Records what the page asks for, so the picture can place it.
class StageHost implements FloatHost {
  final ValueNotifier<Rect> bounds = ValueNotifier(floatBounds(FloatLayout.pill, expanded: false, screen: screen));
  final ValueNotifier<String> typed = ValueNotifier('');
  @override
  Future<void> enter(FloatLayout layout, {required bool expanded, double listHeight = 160}) async =>
      bounds.value = floatBounds(layout, expanded: expanded, screen: screen, listHeight: listHeight);
  @override
  Future<void> leave() async {}
  @override
  Future<bool> type(String text) async {
    typed.value += text;
    return true;
  }

  @override
  Widget dragArea({required Widget child}) => child;
  @override
  String? get targetTitle => 'Report editor';
}

class Scripted implements SpeechEngine {
  Scripted(this.name, this.text);
  @override
  final String name;
  final String text;
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) async => text;
}

Float32List sentence() {
  final o = <double>[];
  final r = math.Random(1);
  void add(int ms, bool speech) {
    for (var i = 0; i < sampleRate * ms ~/ 1000; i++) {
      o.add(speech ? 0.2 * math.sin(2 * math.pi * 220 * i / sampleRate) : (r.nextDouble() - 0.5) * 0.002);
    }
  }

  add(300, false);
  add(1500, true);
  add(2600, false);
  return Float32List.fromList(o);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('pictures of the floating window', (tester) async {
    await windowManager.ensureInitialized();
    await windowManager.setBounds(screen);
    final dir = Directory.systemTemp.createTempSync('rad_float_shots');
    addTearDown(() => dir.deleteSync(recursive: true));
    const heard = 'reduction in intravertebral disc spaces more pronounced at C4 C5 and C5 C6 levels';
    const better = 'Reduction in intervertebral disc spaces, more pronounced at C4-C5 and C6-C7 levels.';
    final services = await AppServices.start(
      keyStore: FixedKeyStore(Uint8List.fromList(List.generate(32, (i) => i))),
      dataDirectory: dir,
      engineLoader: () async => Engines(Scripted('fast', heard), Scripted('re-check', better)),
    );
    final host = StageHost();
    // A plain stand-in for the other program, with the floating window on top at its real size.
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: radTheme(dark: dark),
      home: Stack(
        children: [
          Positioned.fill(
            child: Container(
              color: const Color(0xFFC9CED4),
              padding: const EdgeInsets.all(40),
              child: Container(
                color: Colors.white,
                padding: const EdgeInsets.all(40),
                child: ValueListenableBuilder<String>(
                  valueListenable: host.typed,
                  builder: (_, text, _) => Text(
                    'Other program (PACS, RIS or Word): report text box\n\n$text',
                    style: const TextStyle(fontSize: 20, height: 1.6, color: Color(0xFF16202B), fontFamily: 'serif', decoration: TextDecoration.none, fontWeight: FontWeight.normal),
                  ),
                ),
              ),
            ),
          ),
          ValueListenableBuilder<Rect>(
            valueListenable: host.bounds,
            builder: (_, r, child) => Positioned.fromRect(rect: r, child: child!),
            child: ClipRect(child: FloatPage(services: services, host: host, audioSource: () => MemoryAudioSource(sentence()))),
          ),
        ],
      ),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(String name) async {
      await settle();
      await Process.run('import', ['-window', 'root', '$out/$name.png']);
    }

    await settle();
    await shot('1-pill-idle');
    await tester.tap(find.byKey(const Key('float-menu')));
    await shot('0-pill-menu');
    await tester.tap(find.byKey(const Key('float-menu')));
    await settle();
    await tester.tap(find.byKey(const Key('float-dictate')));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await shot('2-pill-after-dictation');
    await tester.tap(find.byKey(const Key('float-count')));
    await shot('3-pill-checks-open');
    final state = tester.state<FloatPageState>(find.byType(FloatPage));
    for (final (layout, name) in [(FloatLayout.bar, '4-bar'), (FloatLayout.side, '5-side'), (FloatLayout.strip, '6-strip')]) {
      await tester.tap(find.byKey(const Key('float-menu')));
      await settle();
      await tester.tap(find.byKey(Key('float-menu-${layout.label}')));
      await shot(name);
    }
    expect(state.untyped, isEmpty);
  }, skip: out.isEmpty, timeout: const Timeout(Duration(minutes: 5)));
}
