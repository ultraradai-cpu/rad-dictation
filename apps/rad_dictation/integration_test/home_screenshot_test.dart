// Pictures of the home screen with the logo, in both colour schemes. Run under xvfb:
//   xvfb-run -a -s "-screen 0 1280x720x24" flutter test integration_test/home_screenshot_test.dart -d linux --dart-define=OUT=<folder>
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rad_dictation/src/home_page.dart';
import 'package:rad_dictation/src/services.dart';
import 'package:rad_dictation/src/theme.dart';

const out = String.fromEnvironment('OUT');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('home screen pictures', (tester) async {
    final dir = Directory.systemTemp.createTempSync('rad_home');
    addTearDown(() => dir.deleteSync(recursive: true));
    final services = await AppServices.start(keyStore: FixedKeyStore(Uint8List.fromList(List.generate(32, (i) => i))), dataDirectory: dir);
    for (final id in ['r-20261202-091500', 'r-20261202-094230', 'r-20261202-101845']) {
      services.store.create(id);
    }
    for (final dark in [false, true]) {
      await tester.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: radTheme(dark: dark), home: HomePage(services: services)));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await Process.run('import', ['-window', 'root', '$out/home-${dark ? 'dark' : 'light'}.png']);
    }
  }, skip: out.isEmpty);
}
