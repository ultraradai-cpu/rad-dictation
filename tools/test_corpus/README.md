# 1,200-sentence test corpus (development only)

- `gen.py` writes 1,200 radiology sentences from 26 report patterns (USG, CT, MRI, X-ray,
  Doppler), each with a spoken form, the true text and its key terms (side, number, unit,
  negation, look-alike, medical).
- `tts.py` speaks them with Google Translate's voice in four accents (Indian 40%, US, UK,
  Australian); a third get room noise, a third are 20% faster.
- `run_engines.py` runs MedASR and Parakeet (sherpa-onnx) over the audio.
- `score.py` (with `norm.py`) scores each engine and the merged text.

The sentences and both engines' output are kept as test fixtures in
`packages/rad_core/test/fixtures/big_*`, and `merge_sweep_big_test.dart` changes every key
term in both directions and requires a flag every time.
Paths inside the scripts point at a scratch folder; change them before running.
