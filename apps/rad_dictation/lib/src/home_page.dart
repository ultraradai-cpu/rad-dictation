import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'float_host.dart';
import 'float_page.dart';
import 'mic_page.dart';
import 'report_page.dart';
import 'services.dart';
import 'setup_page.dart';
import 'words_page.dart';

/// The list of reports, and the way into set-up.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.services});
  final AppServices services;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  AppServices get s => widget.services;

  Future<void> _open(String id, {bool create = false}) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReportPage(services: s, reportId: id, create: create)));
    if (mounted) setState(() {});
  }

  /// `r-20261201-101502` -> `1 Dec 2026, 10:15`
  static String label(String id) {
    final m = RegExp(r'^r-(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})').firstMatch(id);
    if (m == null) return id;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final month = int.parse(m[2]!);
    if (month < 1 || month > 12) return id;
    return '${int.parse(m[3]!)} ${months[month - 1]} ${m[1]}, ${m[4]}:${m[5]}';
  }

  @override
  Widget build(BuildContext context) {
    final ids = s.store.list().reversed.toList();
    final ready = s.models.allInstalled;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 66,
        title: const VaaniWordmark(),
        actions: [
          TextButton.icon(
            key: const Key('open-float'),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => FloatPage(
                        services: s,
                        host: platformFloatHost(
                          placement: () => s.settings.floatPlacement,
                          onMoved: (layout, to) => s.settings.floatPlacement = s.settings.floatPlacement.moved(layout, to),
                        ),
                      )));
              if (mounted) setState(() {});
            },
            icon: const Icon(Icons.picture_in_picture_alt_outlined),
            label: const Text('Dictate into another program'),
          ),
          TextButton.icon(
            key: const Key('open-mic'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MicPage(services: s))),
            icon: const Icon(Icons.mic_none),
            label: const Text('Microphone'),
          ),
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WordsPage(services: s))),
            icon: const Icon(Icons.spellcheck),
            label: const Text('My words'),
          ),
          TextButton.icon(
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SetupPage(services: s)));
              if (mounted) setState(() {});
            },
            icon: Icon(ready ? Icons.check_circle_outline : Icons.download),
            label: const Text('Speech models'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('new-report'),
        onPressed: () => _open(s.newReportId(), create: true),
        icon: const Icon(Icons.add),
        label: const Text('New report'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!ready)
            MaterialBanner(
              content: const Text('The speech models are not installed yet. You can type reports, but dictation needs the models.'),
              actions: [
                TextButton(
                  onPressed: () async {
                    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SetupPage(services: s)));
                    if (mounted) setState(() {});
                  },
                  child: const Text('Install'),
                ),
              ],
            ),
          Expanded(
            child: ids.isEmpty
                ? const Center(child: Text('No reports yet. Press "New report" to start.'))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    itemCount: ids.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) => ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: Text(label(ids[i])),
                      subtitle: Text(ids[i]),
                      onTap: () => _open(ids[i]),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              'Reports are stored encrypted on this computer only. Nothing is sent anywhere.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
