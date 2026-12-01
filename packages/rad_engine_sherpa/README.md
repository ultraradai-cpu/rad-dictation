# rad_engine_sherpa

Speech engines for `rad_core` that run on the user's computer with sherpa-onnx.

- `SherpaModelKind.parakeetTdt`: NVIDIA Parakeet TDT 0.6B v2, int8. Draft text while speaking.
- `SherpaModelKind.medAsrCtc`: Google MedASR, int8. Re-check at each pause. May only be shipped
  under Google's Health AI Developer Foundations terms (see `docs/medasr-licence-notes.md`).

Each engine runs in its own isolate. This package needs Flutter because sherpa-onnx ships its
native libraries as Flutter plugins; `rad_core` stays pure Dart.

The unit tests here do not load a model. Loading real models is tested by the app's integration
test (`apps/rad_dictation/integration_test`).
