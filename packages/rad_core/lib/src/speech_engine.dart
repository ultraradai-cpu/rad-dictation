/// The one contract every speech model sits behind.
///
/// The core never talks to a model directly. A fast model for live text and a
/// stronger model for the re-check both implement this, so either can be
/// swapped without touching the controller.
library;

import 'dart:typed_data';

abstract interface class SpeechEngine {
  /// Shown in logs and stored with results, e.g. `parakeet-0.6b-int8`.
  String get name;

  /// Transcribes mono audio at [sampleRate] Hz, samples in the range -1..1.
  ///
  /// [prompt] is an optional vocabulary hint (study type, user's terms).
  /// Engines that cannot use one ignore it.
  Future<String> transcribe(Float32List samples, {String? prompt});
}
