import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'services.dart';
import 'theme.dart';
import 'ui.dart';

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
      _errors[spec] = e is ModelCheckFailed ? e.message : '$e';
    }
    if (mounted) setState(() => _progress.remove(spec));
  }

  @override
  Widget build(BuildContext context) {
    final models = widget.services.models;
    final installed = allModels.where(models.isInstalled).length;
    return RadPage(
      title: const Text('Speech models'),
      maxWidth: 980,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PageIntro('Dictation runs on this computer. It needs two models, downloaded once (about 600 MB in all). '
              'After that the app works without the internet.'),
          SectionHeading('Models', trailing: Muted('$installed of ${allModels.length} installed', size: 13.5)),
          const TableLine(header: true, flex: [6, -90, -230], cells: [Text('MODEL'), Text('SIZE'), Text('STATUS')]),
          for (final spec in allModels) _row(spec, models.isInstalled(spec)),
          const SectionHeading('No internet on this computer?'),
          const PageIntro('Download the two model folders on another computer, unpack them, and copy them into this folder:'),
          const SizedBox(height: 8),
          SelectableText(models.directory.path, style: const TextStyle(fontSize: 13.5, fontFamily: 'Consolas', fontFamilyFallback: ['Liberation Mono', 'monospace'])),
        ],
      ),
    );
  }

  Widget _row(ModelSpec spec, bool installed) {
    final rad = context.rad;
    final progress = _progress.containsKey(spec);
    final needsTerms = spec.termsUrl != null && !installed;
    final Widget status;
    if (installed) {
      status = Row(children: [Icon(Icons.check, size: 18, color: rad.ok), const SizedBox(width: 6), Text('Installed', style: TextStyle(fontSize: 14, color: rad.ok))]);
    } else if (progress) {
      final f = _progress[spec];
      status = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(value: f, minHeight: 4),
          const SizedBox(height: 6),
          Muted(f == null ? 'Unpacking...' : 'Downloading ${(f * 100).round()}%'),
        ],
      );
    } else {
      status = FilledButton(
        key: Key('download-${spec.folder}'),
        onPressed: needsTerms && !_accepted.contains(spec) ? null : () => _download(spec),
        child: const Text('Download'),
      );
    }
    return TableLine(
      flex: const [6, -90, -230],
      minHeight: 72,
      cells: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(spec.title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Muted(spec.use),
              Muted('Licence: ${spec.licence}', size: 12.5),
              if (needsTerms) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    SizedBox(
                      width: 28,
                      height: 28,
                      child: Checkbox(
                        key: Key('accept-${spec.folder}'),
                        value: _accepted.contains(spec),
                        onChanged: (v) => setState(() => v == true ? _accepted.add(spec) : _accepted.remove(spec)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Flexible(child: Text('I have read the terms of use and accept them.', style: TextStyle(fontSize: 13.5))),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 34),
                  child: SelectableText(spec.termsUrl!.replaceFirst('https://', ''), style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.primary)),
                ),
              ],
              if (_errors[spec] != null) ...[
                const SizedBox(height: 6),
                Text(_errors[spec]!.startsWith('The down') ? _errors[spec]! : 'The download did not finish. Check the internet connection and try again.', style: TextStyle(fontSize: 13.5, color: rad.critical)),
                Details(_errors[spec]!),
              ],
            ],
          ),
        ),
        Text('${spec.megabytes} MB', style: const TextStyle(fontSize: 14, fontFeatures: [FontFeature.tabularFigures()])),
        status,
      ],
    );
  }
}
