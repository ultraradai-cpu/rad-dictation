// Pictures of every screen, in light and dark, with made-up content. Run under xvfb:
//   xvfb-run -a -s "-screen 0 1366x768x24" flutter test integration_test/all_screens_test.dart -d linux --dart-define=OUT=<folder>
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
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

const out = String.fromEnvironment('OUT');

class _Host implements FloatHost {
  @override
  Future<void> enter(FloatLayout layout, {required bool expanded, double listHeight = 160}) async {}
  @override
  Future<void> leave() async {}
  @override
  Future<bool> type(String text) async => true;
  @override
  String? get targetTitle => null;
  @override
  Widget dragArea({required Widget child}) => child;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('every screen', (tester) async {
    final dir = Directory.systemTemp.createTempSync('rad_all');
    addTearDown(() => dir.deleteSync(recursive: true));
    final services = await AppServices.start(keyStore: FixedKeyStore(Uint8List.fromList(List.generate(32, (i) => i))), dataDirectory: dir);
    // A few made-up reports: one signed, one with findings, one empty.
    final a = services.store.create('r-20261202-091500');
    a.append(Section.technique, 'Real-time ultrasound of the abdomen and pelvis was performed.', source: Source.template);
    a.append(Section.findings, 'Liver is normal in size and echotexture. No focal lesion is seen.', source: Source.voice);
    a.append(Section.impression, 'No significant abnormality is seen.', source: Source.voice);
    a.sign('Dr A. Example');
    final b = services.store.create('r-20261202-094230');
    b.append(Section.technique, 'Non-contrast CT of the cervical spine with multiplanar reconstructions.', source: Source.template);
    b.append(Section.findings, 'There is straightening of the normal cervical lordotic curvature.', source: Source.voice);
    services.store.create('r-20261202-101845');
    services.words.add('thecal');
    services.words.add('hydroureteronephrosis');
    services.corrections.add('enclave', 'endplate');
    services.corrections.add('milder sites', 'mild ascites');

    services.macros.add('normal liver', 'Liver is normal in size and echotexture. No focal lesion is seen. Intrahepatic biliary radicles are not dilated.');
    services.macros.add('normal left kidney', 'Left kidney is normal in size, position and echotexture. Corticomedullary differentiation is maintained. No calculus or hydronephrosis.');
    services.macros.add('normal right kidney', 'Right kidney is normal in size, position and echotexture. Corticomedullary differentiation is maintained. No calculus or hydronephrosis.');
    services.macros.add('no free fluid', 'No free fluid is seen in the abdomen or pelvis.');

    Future<void> shot(String name, Widget page, {bool settle = true, Future<void> Function()? then}) async {
      for (final dark in [false, true]) {
        await tester.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: radTheme(dark: dark), home: KeyedSubtree(key: ValueKey('$name-$dark'), child: page)));
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        if (then != null) {
          await then();
          for (var i = 0; i < 5; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
        }
        await Process.run('import', ['-window', 'root', '$out/$name-${dark ? 'dark' : 'light'}.png']);
      }
    }

    await shot('1-home', HomePage(services: services));
    await shot('2-report', ReportPage(services: services, reportId: 'r-20261202-094230'));
    await shot('3-models', SetupPage(services: services));
    await shot('4-microphone', MicPage(services: services));
    await shot('5-words', WordsPage(services: services));
    await shot('6-float', FloatPage(services: services, host: _Host()));
    await shot('7-macros', WordsPage(services: services), then: () => tester.tap(find.textContaining('Macros')));
    await shot('8-template-menu', ReportPage(services: services, reportId: 'r-20261202-094230'), then: () => tester.tap(find.byKey(const Key('template-menu'))));
    await shot('9-macro-menu', ReportPage(services: services, reportId: 'r-20261202-094230'), then: () => tester.tap(find.byKey(const Key('macro-menu'))));
    await shot('10-signed', ReportPage(services: services, reportId: 'r-20261202-091500'));
  }, skip: out.isEmpty, timeout: const Timeout(Duration(minutes: 5)));
}
