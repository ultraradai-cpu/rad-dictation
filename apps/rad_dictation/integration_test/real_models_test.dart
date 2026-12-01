// Runs the whole app path with the real speech models and a recorded
// dictation in place of the microphone. Needs a desktop build:
//
//   flutter test integration_test/real_models_test.dart -d linux \
//     --dart-define=MODELS=<folder holding the two model folders> \
//     --dart-define=WAV=<16 kHz mono wav> --dart-define=EXPECT="word one|word two"
//
// Skipped when MODELS or WAV is not given. No recording or model is stored in
// the repository.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rad_core/rad_core.dart';
import 'package:rad_dictation/src/models.dart';
import 'package:rad_dictation/src/report_page.dart';
import 'package:rad_dictation/src/services.dart';

const models = String.fromEnvironment('MODELS');
const wav = String.fromEnvironment('WAV');
const expectWords = String.fromEnvironment('EXPECT');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a recorded dictation becomes a re-checked report with the real models', (tester) async {
    final dir = Directory.systemTemp.createTempSync('rad_app_real');
    addTearDown(() => dir.deleteSync(recursive: true));
    Directory('${dir.path}/models').createSync();
    for (final spec in allModels) {
      Link('${dir.path}/models/${spec.folder}').createSync('$models/${spec.folder}');
    }
    final services = await AppServices.start(keyStore: FixedKeyStore(Uint8List.fromList(List.generate(32, (i) => i))), dataDirectory: dir);
    expect(services.models.allInstalled, isTrue);

    final started = DateTime.now();
    await tester.pumpWidget(MaterialApp(
      home: ReportPage(services: services, reportId: 'r-real', create: true, audioSource: () => WavFileSource(File(wav), realTime: true)),
    ));
    await tester.tap(find.byKey(const Key('dictate')));
    await tester.pump();

    final state = tester.state<ReportPageState>(find.byType(ReportPage));
    var sawLiveText = false;
    // Wait until the Dictate button is back, which means the last sentence was re-checked.
    for (var i = 0; i < 6000; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (state.session.liveText.isNotEmpty) sawLiveText = true;
      if (i > 20 && find.byKey(const Key('dictate')).evaluate().isNotEmpty && tester.widget<FilledButton>(find.byKey(const Key('dictate'))).onPressed != null) break;
    }
    final findings = state.report.text(Section.findings);
    final took = DateTime.now().difference(started).inSeconds;
    // ignore: avoid_print
    print('REAL-MODEL RUN: $took s, ${state.session.sentences.length} sentences, ${state.session.toReview.length} to review, '
        '${state.session.asides.length} side remarks, ${state.session.failures.length} engine failures\nFINDINGS: $findings');
    expect(state.session.failures, isEmpty);
    expect(sawLiveText, isTrue);
    expect(findings.split(' ').length, greaterThan(20));
    for (final w in expectWords.split('|').where((w) => w.isNotEmpty)) {
      expect(findings.toLowerCase(), contains(w.toLowerCase()));
    }
    // The journal on disk is encrypted.
    final longest = findings.split(RegExp(r'[^A-Za-z]+')).reduce((a, b) => b.length > a.length ? b : a);
    expect(File('${dir.path}/reports/r-real.journal.jsonl').readAsStringSync().contains(longest), isFalse);
  }, skip: models.isEmpty || wav.isEmpty, timeout: const Timeout(Duration(minutes: 15)));
}
