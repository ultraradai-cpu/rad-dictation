import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'services.dart';

/// Shows which speech models are installed and downloads the missing ones.
class SetupPage extends StatefulWidget {
  const SetupPage({super.key, required this.services});
  final AppServices services;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  final Map<ModelSpec, double?> _progress = {};
  final Map<ModelSpec, String> _errors = {};
  final Set<ModelSpec> _accepted = {};

  Future<void> _download(ModelSpec spec) async {
    setState(() {
      _progress[spec] = 0;
      _errors.remove(spec);
    });
    try {
      await widget.services.models.download(spec, onProgress: (f) {
        if (mounted) setState(() => _progress[spec] = f);
      });
    } on Object catch (e) {
      _errors[spec] = '$e';
    }
    if (mounted) setState(() => _progress.remove(spec));
  }

  @override
  Widget build(BuildContext context) {
    final models = widget.services.models;
    return Scaffold(
      appBar: AppBar(title: const Text('Speech models')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Dictation runs on this computer. It needs two model files, downloaded once (about 600 MB together). '
            'After that the app works without the internet.',
          ),
          const SizedBox(height: 12),
          for (final spec in allModels)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(models.isInstalled(spec) ? Icons.check_circle : Icons.radio_button_unchecked,
                            color: models.isInstalled(spec) ? Colors.green : null),
                        const SizedBox(width: 8),
                        Expanded(child: Text(spec.title, style: Theme.of(context).textTheme.titleMedium)),
                        Text(models.isInstalled(spec) ? 'Installed' : '${spec.megabytes} MB'),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(spec.use),
                    Text('Licence: ${spec.licence}', style: Theme.of(context).textTheme.bodySmall),
                    if (!models.isInstalled(spec)) ...[
                      if (spec.termsUrl != null) ...[
                        const SizedBox(height: 8),
                        SelectableText('Terms: ${spec.termsUrl}', style: Theme.of(context).textTheme.bodySmall),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _accepted.contains(spec),
                          onChanged: (v) => setState(() => v == true ? _accepted.add(spec) : _accepted.remove(spec)),
                          title: const Text('I have read these terms and accept them.'),
                        ),
                      ],
                      const SizedBox(height: 8),
                      if (_progress.containsKey(spec)) ...[
                        LinearProgressIndicator(value: _progress[spec]),
                        const SizedBox(height: 4),
                        Text(_progress[spec] == null ? 'Unpacking...' : 'Downloading ${(_progress[spec]! * 100).round()}%'),
                      ] else
                        FilledButton.icon(
                          onPressed: spec.termsUrl != null && !_accepted.contains(spec) ? null : () => _download(spec),
                          icon: const Icon(Icons.download),
                          label: const Text('Download'),
                        ),
                      if (_errors[spec] != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: SelectableText('Download failed: ${_errors[spec]}', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          SelectableText(
            'No internet on this computer? Copy the unpacked model folders from another computer into:\n${models.directory.path}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
