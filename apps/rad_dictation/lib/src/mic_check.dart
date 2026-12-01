import 'dart:math' as math;
import 'dart:typed_data';

/// What a short test recording says about the microphone set-up.
class MicCheck {
  const MicCheck({required this.peak, required this.speechLevel, required this.noiseLevel, required this.clippedFraction, required this.problems});

  /// Loudest sample, 0 to 1.
  final double peak;

  /// Average loudness (RMS) while speaking, and while silent.
  final double speechLevel;
  final double noiseLevel;

  /// Share of samples at the very top of the range. Above a tiny amount the
  /// sound is distorted.
  final double clippedFraction;

  /// Plain-language problems, most serious first. Empty means the set-up is fine.
  final List<String> problems;

  bool get ok => problems.isEmpty;

  /// How far speech stands above the room noise, in decibels.
  double get speechAboveNoiseDb => 20 * math.log(math.max(speechLevel, 1e-6) / math.max(noiseLevel, 1e-6)) / math.ln10;
}

/// The app treats sound louder than this as speech (the pause detector's threshold).
const speechThreshold = 0.01;

double _rms(Float32List s) {
  if (s.isEmpty) return 0;
  var sum = 0.0;
  for (final v in s) {
    sum += v * v;
  }
  return math.sqrt(sum / s.length);
}

/// Judges a test recording: [silence] recorded while the user stayed quiet,
/// then [speech] recorded while they read a sentence.
MicCheck checkMic({required Float32List silence, required Float32List speech}) {
  var peak = 0.0;
  var clipped = 0;
  for (final v in speech) {
    final a = v.abs();
    if (a > peak) peak = a;
    if (a >= 0.98) clipped++;
  }
  final noise = _rms(silence);
  // Loudness of the louder half-second blocks only, so pauses between words do not count.
  const block = 8000;
  final blocks = <double>[
    for (var i = 0; i + block <= speech.length; i += block) _rms(Float32List.sublistView(speech, i, i + block)),
  ]..sort();
  final loud = blocks.isEmpty ? _rms(speech) : blocks.sublist(blocks.length ~/ 2).reduce((a, b) => a + b) / (blocks.length - blocks.length ~/ 2);
  final clippedFraction = speech.isEmpty ? 0.0 : clipped / speech.length;
  final check = MicCheck(peak: peak, speechLevel: loud, noiseLevel: noise, clippedFraction: clippedFraction, problems: const []);

  final problems = <String>[
    if (peak < 0.002)
      'No sound arrived. Check that this is the right microphone, that it is not muted, and that Windows allows desktop apps to use the microphone.'
    else if (loud < speechThreshold * 1.5)
      'Your voice is too quiet for the app to tell speech from silence. Raise the input volume in Windows or the gain on the microphone, or move closer.'
    else if (loud < 0.03)
      'Your voice is on the quiet side. Raise the input volume a little or move closer.',
    if (clippedFraction > 0.001) 'The sound is distorting because it is too loud. Lower the input volume or the gain, or move back a little.',
    if (noise >= speechThreshold)
      'The room noise alone is loud enough to be taken for speech, so sentences will not end at your pauses. Lower the gain, move the microphone away from fans, or use a quieter room.'
    else if (peak >= 0.002 && loud >= speechThreshold * 1.5 && check.speechAboveNoiseDb < 15)
      'Your voice is not much louder than the room noise. Move the microphone closer to your mouth or reduce the noise.',
  ];
  return MicCheck(peak: peak, speechLevel: loud, noiseLevel: noise, clippedFraction: clippedFraction, problems: problems);
}
