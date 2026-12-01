import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:rad_core/rad_core.dart';
import 'package:record/record.dart';

import 'mic_check.dart';
import 'mic_source.dart';
import 'services.dart';

const _silentSeconds = 2;
const _speakSeconds = 6;
const _sentence = 'The liver is normal in size and echotexture. No focal lesion is seen in either kidney.';

/// Choose the microphone and test it.
class MicPage extends StatefulWidget {
  const MicPage({super.key, required this.services});
  final AppServices services;

  @override
  State<MicPage> createState() => _MicPageState();
}

class _MicPageState extends State<MicPage> {
  List<InputDevice>? _devices;
  String? _listError;
  MicSource? _mic;
  String _stage = ''; // '', 'silent', 'speak', 'reading'
  var _secondsLeft = 0;
  MicCheck? _result;
  String? _heard;
  String? _error;

  AppServices get s => widget.services;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDevices());
  }

  Future<void> _loadDevices() async {
    final recorder = AudioRecorder();
    try {
      final devices = await recorder.listInputDevices();
      if (mounted) setState(() => _devices = devices);
    } on Object catch (e) {
      if (mounted) setState(() => _listError = '$e');
    } finally {
      await recorder.dispose();
    }
  }

  @override
  void dispose() {
    unawaited(_mic?.stop());
    super.dispose();
  }

  Future<void> _test() async {
    setState(() {
      _result = null;
      _heard = null;
      _error = null;
      _stage = 'silent';
      _secondsLeft = _silentSeconds;
    });
    final mic = _mic = MicSource(device: s.settings.microphone);
    final all = <double>[];
    final started = DateTime.now();
    try {
      await for (final chunk in mic.chunks()) {
        all.addAll(chunk);
        final elapsed = DateTime.now().difference(started).inMilliseconds / 1000;
        if (!mounted) break;
        if (elapsed >= _silentSeconds + _speakSeconds) break;
        setState(() {
          _stage = elapsed < _silentSeconds ? 'silent' : 'speak';
          _secondsLeft = ((elapsed < _silentSeconds ? _silentSeconds : _silentSeconds + _speakSeconds) - elapsed).ceil();
        });
      }
    } on Object catch (e) {
      _error = '$e';
    }
    await mic.stop();
    if (!mounted) return;
    if (_error != null || all.isEmpty) {
      setState(() {
        _stage = '';
        _error ??= 'No sound arrived from the microphone.';
      });
      return;
    }
    final samples = Float32List.fromList(all);
    final cut = (_silentSeconds * sampleRate).clamp(0, samples.length);
    // The first 0.3 s is left out: many microphones click when they start.
    final silence = Float32List.sublistView(samples, (0.3 * sampleRate).round().clamp(0, cut), cut);
    final speech = Float32List.sublistView(samples, cut);
    final result = checkMic(silence: silence, speech: speech);
    setState(() {
      _result = result;
      _stage = s.models.allInstalled && result.peak >= 0.002 ? 'reading' : '';
    });
    if (_stage == 'reading') {
      try {
        final engines = await s.engines();
        final text = await engines.recheck.transcribe(speech);
        if (mounted) setState(() => _heard = text);
      } on Object catch (e) {
        if (mounted) setState(() => _error = 'The speech models could not read the recording: $e');
      }
      if (mounted) setState(() => _stage = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chosen = s.settings.microphone;
    final devices = _devices;
    final chosenMissing = chosen != null && devices != null && !devices.any((d) => d.id == chosen.id);
    final testing = _stage == 'silent' || _stage == 'speak';
    return Scaffold(
      appBar: AppBar(title: const Text('Microphone')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Which microphone', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (_listError != null)
            SelectableText('The list of microphones could not be read: $_listError', style: TextStyle(color: theme.colorScheme.error))
          else if (devices == null)
            const LinearProgressIndicator()
          else
            RadioGroup<String>(
              groupValue: chosenMissing ? '' : (chosen?.id ?? ''),
              onChanged: testing
                  ? (_) {}
                  : (id) {
                      final device = id == null || id.isEmpty ? null : devices.firstWhere((d) => d.id == id);
                      s.settings.microphone = device;
                      setState(() => _result = null);
                    },
              child: Column(
                children: [
                  const RadioListTile<String>(value: '', title: Text('Windows default'), subtitle: Text('Whatever is set as the input device in Windows sound settings')),
                  for (final d in devices) RadioListTile<String>(value: d.id, title: Text(d.label.isEmpty ? d.id : d.label)),
                ],
              ),
            ),
          if (chosenMissing)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('The microphone chosen earlier ("${chosen.label}") is not connected. The Windows default is used until it is back.',
                  style: TextStyle(color: theme.colorScheme.error)),
            ),
          if (devices != null && devices.isEmpty) const Text('Windows reports no microphone. Connect one and open this page again.'),
          const Divider(height: 32),
          Text('Test it', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text('The test takes 8 seconds: stay silent for 2 seconds, then read the sentence aloud at your normal dictation speed.'),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text('"$_sentence"', style: theme.textTheme.titleMedium),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton.icon(
                key: const Key('test-mic'),
                onPressed: testing || _stage == 'reading' ? null : _test,
                icon: const Icon(Icons.mic),
                label: const Text('Start test'),
              ),
              const SizedBox(width: 16),
              if (testing) ...[
                Text(_stage == 'silent' ? 'Stay silent... $_secondsLeft' : 'Read the sentence now... $_secondsLeft',
                    style: theme.textTheme.titleMedium?.copyWith(color: _stage == 'speak' ? theme.colorScheme.primary : null)),
                const SizedBox(width: 16),
                if (_mic != null)
                  SizedBox(width: 160, child: ValueListenableBuilder<double>(valueListenable: _mic!.level, builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 8))),
              ],
              if (_stage == 'reading') const Text('Reading your recording with the speech model...'),
            ],
          ),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: SelectableText(_error!, style: TextStyle(color: theme.colorScheme.error))),
          if (_result != null) ...[
            const SizedBox(height: 16),
            _resultCard(_result!),
          ],
          if (_heard != null) ...[
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                title: const Text('What the app heard'),
                subtitle: SelectableText(_heard!.isEmpty ? '(nothing)' : _heard!),
              ),
            ),
          ] else if (_result != null && !s.models.allInstalled)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Install the speech models to also see what the app hears.'),
            ),
        ],
      ),
    );
  }

  Widget _resultCard(MicCheck r) {
    final theme = Theme.of(context);
    String pct(double v) => '${(v * 100).round()}%';
    return Card(
      key: const Key('mic-result'),
      color: r.ok ? Colors.green.shade50 : theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(r.ok ? 'The microphone set-up is fine.' : 'The microphone set-up needs a change.', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final p in r.problems) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('• $p')),
            const SizedBox(height: 4),
            Text(
              'Voice level ${pct(r.speechLevel)}, loudest point ${pct(r.peak)}, room noise ${(r.noiseLevel * 100).toStringAsFixed(1)}%, '
              'voice above noise ${r.speechAboveNoiseDb.round()} dB.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
