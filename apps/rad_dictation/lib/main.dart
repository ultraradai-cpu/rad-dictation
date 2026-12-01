import 'package:material_ui/material_ui.dart';

import 'src/home_page.dart';
import 'src/services.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(RadDictationApp(services: AppServices.start()));
}

class RadDictationApp extends StatelessWidget {
  const RadDictationApp({super.key, required this.services});

  final Future<AppServices> services;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF1F5FA8));
    return MaterialApp(
      title: 'Rad Dictation',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: scheme, useMaterial3: true, visualDensity: VisualDensity.compact),
      home: FutureBuilder<AppServices>(
        future: services,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: SelectableText(
                    'The app could not start.\n\n${snapshot.error}\n\n'
                    'If this mentions a damaged file or a wrong key, the stored reports were changed outside the app '
                    'or the Windows account that created them is not the one signed in now.',
                  ),
                ),
              ),
            );
          }
          if (!snapshot.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
          return HomePage(services: snapshot.data!);
        },
      ),
    );
  }
}
