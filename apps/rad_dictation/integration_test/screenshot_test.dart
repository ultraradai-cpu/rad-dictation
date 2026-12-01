// Takes pictures of the report screen in both colour schemes, with scripted
// engines. For looking at the design; run under xvfb:
//
//   xvfb-run -a -s "-screen 0 1440x900x24" flutter test integration_test/screenshot_test.dart -d linux --dart-define=OUT=<folder>
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rad_core/rad_core.dart';
import 'package:rad_dictation/src/report_page.dart';
import 'package:rad_dictation/src/services.dart';
import 'package:rad_dictation/src/theme.dart';

const out = String.fromEnvironment('OUT');

class Scripted implements SpeechEngine {
  Scripted(this.name, this.texts);
  @override
  final String name;
  final List<String> texts;
  var _i = 0;
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) async => texts[_i < texts.length ? _i++ : texts.length - 1];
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

  testWidgets('pictures of the report screen', (tester) async {
    final dir = Directory.systemTemp.createTempSync('rad_shots');
    addTearDown(() => dir.deleteSync(recursive: true));
    const heard = 'diffuse degenerative changes are noted in the form of marginal anterior and posterior enclave osteophytes and reduction in intravertebral disc spaces more pronounced at C4 C5 and C5 C6 levels';
    const better = 'Diffuse degenerative changes are noted in the form of marginal anterior and posterior endplate osteophytes and reduction in intervertebral disc spaces, more pronounced at C4-C5 and C6-C7 levels.';
    final services = await AppServices.start(
      keyStore: FixedKeyStore(Uint8List.fromList(List.generate(32, (i) => i))),
      dataDirectory: dir,
      engineLoader: () async => Engines(Scripted('fast', [heard]), Scripted('re-check', [better])),
    );
    await tester.pumpWidget(ValueListenableBuilder<bool>(
      valueListenable: services.settings.dark,
      builder: (context, dark, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: radTheme(dark: dark),
        home: ReportPage(services: services, reportId: 'r-shot', create: true, audioSource: () => MemoryAudioSource(sentence())),
      ),
    ));
    await tester.enterText(find.byKey(const Key('section-clinicalDetails')), 'Neck pain for three months. No history of trauma.');
    await tester.enterText(find.byKey(const Key('section-technique')), 'Non-contrast CT of the cervical spine with multiplanar reconstructions.');
    await tester.enterText(find.byKey(const Key('section-findings')), 'There is straightening of the normal cervical lordotic curvature, likely due to paraspinal muscle spasm.');
    await tester.tap(find.text('FINDINGS'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('dictate')));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    Future<void> shot(String name) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await Process.run('import', ['-window', 'root', '$out/$name.png']);
    }

    await shot('dark');
    await tester.tap(find.text('Light'));
    await shot('light');
  }, skip: out.isEmpty, timeout: const Timeout(Duration(minutes: 5)));
}
