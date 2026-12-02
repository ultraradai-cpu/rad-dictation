import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:window_manager/window_manager.dart';

import 'src/float_host.dart';
import 'src/home_page.dart';
import 'src/recovery_page.dart';
import 'src/services.dart';
import 'src/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows || Platform.isLinux) {
    await windowManager.ensureInitialized();
    await windowManager.setMinimumSize(mainMinimumSize);
  }
  runApp(const RadDictationApp());
}

/// The name shown to users. The code's own names (rad_dictation) are unchanged.
const appName = 'Contrast Vaani';

class RadDictationApp extends StatefulWidget {
  const RadDictationApp({super.key, this.start = AppServices.start});

  /// Opens the data. Replaced in tests.
  final Future<AppServices> Function({KeyStore? keyStore, Directory? dataDirectory, Future<Engines> Function()? engineLoader}) start;

  @override
  State<RadDictationApp> createState() => _RadDictationAppState();
}

class _RadDictationAppState extends State<RadDictationApp> {
  late Future<AppServices> _services = widget.start();

  void _retry() => setState(() => _services = widget.start());

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppServices>(
      future: _services,
      builder: (context, snapshot) {
        final loaded = snapshot.data;
        if (loaded == null) {
          return _app(dark: true, home: StartProblemPage(error: snapshot.error, onRetry: _retry));
        }
        return ValueListenableBuilder<bool>(
          valueListenable: loaded.settings.dark,
          builder: (context, dark, _) => _app(dark: dark, home: HomePage(services: loaded)),
        );
      },
    );
  }

  Widget _app({required bool dark, required Widget home}) =>
      MaterialApp(title: appName, debugShowCheckedModeBanner: false, theme: radTheme(dark: dark), home: home);
}
