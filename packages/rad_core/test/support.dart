import 'dart:math' as math;
import 'dart:typed_data';

import 'package:rad_core/rad_core.dart';

/// Builds test audio: a tone stands in for speech, near-silence for a pause.
/// Each part is (milliseconds, isSpeech).
Float32List audio(List<(int, bool)> parts) {
  final out = <double>[];
  final rng = math.Random(1);
  for (final (ms, speech) in parts) {
    final n = sampleRate * ms ~/ 1000;
    for (var i = 0; i < n; i++) {
      out.add(speech ? 0.2 * math.sin(2 * math.pi * 220 * i / sampleRate) : (rng.nextDouble() - 0.5) * 0.002);
    }
  }
  return Float32List.fromList(out);
}

/// A scripted engine. [reply] receives the call number (from 1) and the audio.
class FakeEngine implements SpeechEngine {
  FakeEngine(this.name, this.reply);

  @override
  final String name;
  final Future<String> Function(int call, Float32List samples) reply;
  final List<int> lengthsMs = [];
  final List<String?> prompts = [];

  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) {
    lengthsMs.add(samples.length * 1000 ~/ sampleRate);
    prompts.add(prompt);
    return reply(lengthsMs.length, samples);
  }
}
