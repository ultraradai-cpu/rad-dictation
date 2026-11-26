/// Finds where each spoken sentence starts and ends, by loudness.
///
/// Speech starts when the audio has been loud for a short while, and ends
/// after a pause. This is deliberately simple; it can be replaced by a trained
/// voice detector behind the same methods without changing the controller.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'audio.dart';

sealed class SegmentEvent {}

/// The speaker started talking.
class SpeechStart extends SegmentEvent {}

/// The speaker paused. [samples] is the whole sentence, with a little quiet
/// kept at both ends.
class SpeechEnd extends SegmentEvent {
  SpeechEnd(this.samples);
  final Float32List samples;
}

class Segmenter {
  Segmenter({this.threshold = 0.01, this.pauseMs = 700, this.minSpeechMs = 120, this.padMs = 150});

  /// Loudness (root mean square, 0..1) above which a chunk counts as speech.
  final double threshold;

  /// Quiet time that ends a sentence.
  final int pauseMs;

  /// Loud time needed before speech is considered started. Stops a click or a
  /// cough from opening a sentence.
  final int minSpeechMs;

  /// Quiet audio kept before and after the sentence.
  final int padMs;

  final List<Float32List> _lead = []; // recent quiet audio, kept as padding
  final List<Float32List> _trial = []; // loud audio not yet long enough to count
  final List<Float32List> _sentence = [];
  bool _inSpeech = false;
  int _silenceSamples = 0;

  bool get inSpeech => _inSpeech;

  /// The sentence so far, while the speaker is still talking.
  Float32List get current => _join(_sentence);

  /// Feeds one chunk. Returns what happened because of it, in order.
  List<SegmentEvent> add(Float32List chunk) {
    final events = <SegmentEvent>[];
    final loud = _rms(chunk) > threshold;
    if (!_inSpeech) {
      if (loud) {
        _trial.add(chunk);
        if (_length(_trial) >= _samples(minSpeechMs)) {
          _sentence
            ..addAll(_lead)
            ..addAll(_trial);
          _lead.clear();
          _trial.clear();
          _inSpeech = true;
          _silenceSamples = 0;
          events.add(SpeechStart());
        }
      } else {
        _lead
          ..addAll(_trial)
          ..add(chunk);
        _trial.clear();
        while (_lead.length > 1 && _length(_lead) - _lead.first.length >= _samples(padMs)) {
          _lead.removeAt(0);
        }
      }
      return events;
    }
    _sentence.add(chunk);
    if (loud) {
      _silenceSamples = 0;
    } else {
      _silenceSamples += chunk.length;
      if (_silenceSamples >= _samples(pauseMs)) events.add(_end());
    }
    return events;
  }

  /// Call when the audio stops. Returns the unfinished sentence, if any.
  SpeechEnd? flush() => _inSpeech ? _end() : null;

  SpeechEnd _end() {
    final all = _join(_sentence);
    final drop = math.max(0, _silenceSamples - _samples(padMs));
    final kept = Float32List.fromList(all.sublist(0, all.length - drop));
    _sentence.clear();
    _lead.clear();
    _inSpeech = false;
    _silenceSamples = 0;
    return SpeechEnd(kept);
  }

  static int _samples(int ms) => sampleRate * ms ~/ 1000;
  static int _length(List<Float32List> parts) => parts.fold(0, (n, p) => n + p.length);

  static Float32List _join(List<Float32List> parts) {
    final out = Float32List(_length(parts));
    var at = 0;
    for (final p in parts) {
      out.setRange(at, at + p.length, p);
      at += p.length;
    }
    return out;
  }

  static double _rms(Float32List x) {
    if (x.isEmpty) return 0;
    var sum = 0.0;
    for (final v in x) {
      sum += v * v;
    }
    return math.sqrt(sum / x.length);
  }
}
