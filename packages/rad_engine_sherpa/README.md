# rad_engine_sherpa

Placeholder. Nothing is implemented here yet.

This package will hold the product's real speech engines: classes that implement `SpeechEngine` from `rad_core`
using the `sherpa_onnx` library, so Parakeet and Whisper run fully on the device.

It is separate from `rad_core` because `sherpa_onnx` requires the Flutter SDK, while `rad_core` is plain Dart and
is tested without Flutter. It has to be written and tested on a machine with Flutter installed (the Windows PC),
with a microphone.

Until then, `tools/dev_engine` drives the same models through Python for testing with recorded audio.

To do:
- `ParakeetEngine` and `WhisperEngine` implementing `SpeechEngine`.
- Check whether the sherpa-onnx Whisper engine accepts a vocabulary prompt; if not, find another way to pass
  radiology terms.
- Measure speed on the target PC, on CPU and on the graphics card.
