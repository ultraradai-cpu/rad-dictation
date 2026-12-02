import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:rad_core/rad_core.dart';
import 'package:record/record.dart';

import 'mic_check.dart';
import 'mic_source.dart';
import 'services.dart';
import 'theme.dart';
import 'ui.dart';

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
    final rad = context.rad;
    final chosen = s.settings.microphone;
    final devices = _devices;
    final chosenMissing = chosen != null && devices != null && !devices.any((d) => d.id == chosen.id);
    final testing = _stage == 'silent' || _stage == 'speak';

    final choose = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeading('Microphone to use', top: 0),
        if (_listError != null) ...[
          const Text('The list of microphones could not be read, so the Windows default microphone is used.', style: TextStyle(fontSize: 14, height: 1.45)),
          Details(_listError!),
        ] else if (devices == null)
          const LinearProgressIndicator(minHeight: 2)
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
                _choice('', 'Windows default', 'The input chosen in Windows sound settings'),
                for (final d in devices) _choice(d.id, d.label.isEmpty ? d.id : d.label, null),
              ],
            ),
          ),
        if (chosenMissing) ...[
          const SizedBox(height: 10),
          Text('"${chosen.label}", chosen earlier, is not connected. The Windows default is used until it is back.', style: TextStyle(fontSize: 13.5, color: rad.critical)),
        ],
        if (devices != null && devices.isEmpty) const Muted('Windows reports no microphone. Connect one and open this screen again.'),
      ],
    );

    final test = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeading('Test it', top: 0),
        const Muted('Eight seconds: stay silent for two, then read this sentence at your normal dictation speed.', size: 14),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(border: Border.all(color: rad.line), borderRadius: BorderRadius.circular(6)),
          child: const Text(_sentence, style: TextStyle(fontSize: 16, height: 1.5)),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            FilledButton.icon(
              key: const Key('test-mic'),
              onPressed: testing || _stage == 'reading' ? null : _test,
              icon: const Icon(Icons.mic, size: 18),
              label: Text(_result == null ? 'Start test' : 'Test again'),
            ),
            const SizedBox(width: 16),
            if (testing) ...[
              Text(_stage == 'silent' ? 'Stay silent  $_secondsLeft' : 'Read now  $_secondsLeft',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _stage == 'speak' ? Theme.of(context).colorScheme.primary : null)),
              const SizedBox(width: 16),
              if (_mic != null)
                SizedBox(width: 140, child: ValueListenableBuilder<double>(valueListenable: _mic!.level, builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 6))),
            ],
            if (_stage == 'reading') const Muted('Reading your recording...', size: 14),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text('The test could not record. Check that the microphone is connected and allowed in Windows privacy settings.', style: TextStyle(fontSize: 14, color: rad.critical)),
          Details(_error!),
        ],
        if (_result != null) _resultBlock(_result!),
        if (_heard != null) ...[
          const SectionHeading('What the app heard'),
          SelectableText(_heard!.isEmpty ? 'Nothing.' : _heard!, style: const TextStyle(fontSize: 15, height: 1.5)),
        ] else if (_result != null && !s.models.allInstalled) ...[
          const SizedBox(height: 12),
          const Muted('Install the speech models to also see what the app hears.'),
        ],
      ],
    );

    return RadPage(
      title: const Text('Microphone'),
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth > 760
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 330, child: choose), const SizedBox(width: 48), Expanded(child: test)])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [choose, const SizedBox(height: 28), test]),
      ),
    );
  }

  Widget _choice(String value, String title, String? note) => RadioListTile<String>(
        value: value,
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(title, style: const TextStyle(fontSize: 14.5)),
        subtitle: note == null ? null : Muted(note, size: 12.5),
      );

  Widget _resultBlock(MicCheck r) {
    final rad = context.rad;
    String pct(double v) => '${(v * 100).round()}%';
    Widget figure(String label, String value) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Muted(label, size: 12.5), const SizedBox(height: 2), Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]))],
        );
    return Column(
      key: const Key('mic-result'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeading(r.ok ? 'Result: the set-up is fine' : 'Result: change the set-up'),
        if (r.ok) Text('Your voice is clear and well above the room noise.', style: TextStyle(fontSize: 14, color: rad.ok)),
        for (final p in r.problems) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(p, style: TextStyle(fontSize: 14, height: 1.45, color: rad.critical))),
        const SizedBox(height: 12),
        Wrap(spacing: 36, runSpacing: 12, children: [
          figure('Voice level', pct(r.speechLevel)),
          figure('Loudest point', pct(r.peak)),
          figure('Room noise', '${(r.noiseLevel * 100).toStringAsFixed(1)}%'),
          figure('Voice above noise', '${r.speechAboveNoiseDb.round()} dB'),
        ]),
      ],
    );
  }
}
