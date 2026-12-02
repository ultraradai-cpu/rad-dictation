import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:window_manager/window_manager.dart';

import 'src/float_host.dart';
import 'src/home_page.dart';
import 'src/services.dart';
import 'src/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows || Platform.isLinux) {
    await windowManager.ensureInitialized();
    await windowManager.setMinimumSize(mainMinimumSize);
  }
  runApp(RadDictationApp(services: AppServices.start()));
}

/// The name shown to users. The code's own names (rad_dictation) are unchanged.
const appName = 'Contrast Vaani';

class RadDictationApp extends StatelessWidget {
  const RadDictationApp({super.key, required this.services});

  final Future<AppServices> services;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppServices>(
      future: services,
      builder: (context, snapshot) {
        final loaded = snapshot.data;
        if (loaded == null) {
          return _app(dark: true, home: _waiting(snapshot.error));
        }
        return ValueListenableBuilder<bool>(
          valueListenable: loaded.settings.dark,
          builder: (context, dark, _) => _app(
            dark: dark,
            home: HomePage(services: loaded),
          ),
        );
      },
    );
  }

  Widget _app({required bool dark, required Widget home}) => MaterialApp(
    title: appName,
    debugShowCheckedModeBanner: false,
    theme: radTheme(dark: dark),
    home: home,
  );

  Widget _waiting(Object? error) => Scaffold(
    body: Center(
      child: error == null
          ? const CircularProgressIndicator()
          : Padding(
              padding: const EdgeInsets.all(32),
              child: SelectableText(
                'The app could not start.\n\n$error\n\n'
                'If this mentions a damaged file or a wrong key, the stored reports were changed outside the app '
                'or the Windows account that created them is not the one signed in now.',
              ),
            ),
    ),
  );
}
