# Contrast Vaani

The product is called **Contrast Vaani**. The repository and the code keep their working name, `rad-dictation`.

Offline radiology dictation and report checking. Windows first; Android and iOS later on the same core.

Status: first working Windows build. Not yet tried by a radiologist on a real Windows PC, and accuracy on real
voices is not yet measured. Not for use on patients.

## Layout

| Path | What it is |
|---|---|
| `apps/rad_dictation` | The Flutter app (Windows; also builds on Linux for testing). Report list, dictation with live draft text and a background re-check, review list, report checks, templates, sign-off, export, personal word list, model download. |
| `packages/rad_core` | Pure Dart core shared by every platform: formatter, report model with edit history, encrypted report store with autosave and crash recovery, speech engine interface, pause detector, two-pass controller, merge of the two engines' text, personal word list, dictation session, templates, export. No AI model and no UI inside. |
| `packages/rad_checks` | Pure Dart, rules only: compares the impression with the findings (side, present or absent, normal against abnormal, measurements, sex, ileum/ilium). |
| `packages/rad_engine_sherpa` | On-device speech engines built on sherpa-onnx: MedASR for the live and final text, Parakeet as the second opinion that flags doubtful words (see `docs/engine-layers.md`). Needs Flutter. |
| `tools/dev_engine` | Development only. Drives the core with real models through Python on recorded audio, and scores the merge. |
| `docs/` | Design decisions and test notes. Start with `docs/app.md`. |

## Getting the Windows app

Every push builds it on GitHub: open the repository's **Actions** tab, pick the latest green **app** run, and download
the `contrast-vaani-windows` file at the bottom. Unzip it and run `contrast_vaani.exe`. On first run open
**Speech models** and download the two models (about 600 MB, once).

## Working on the core

Requires the Dart SDK (3.5 or newer).

```bash
cd packages/rad_core
dart pub get
dart test
dart analyze
```

## Rules for this codebase

1. A crash or a lost report is the most serious kind of bug. Every edit is written to disk before it is shown as saved.
2. The formatter tidies text and never changes its meaning. It reports every change it makes.
3. Nothing is silently deleted from a dictation. Self-corrections are marked, not removed.
4. Every change to a report is an event with a source (voice, keyboard, formatter, template), so the history can be replayed.
5. A signed report cannot be edited until it is explicitly reopened, and reopening is itself recorded.
6. No patient data, recordings or model files are committed.

## Running the controller on a recording

Development only. Needs Python with `sherpa-onnx`, `faster-whisper`, `soundfile` and `numpy`, and a Parakeet model
folder from the sherpa-onnx releases. The recording must be a 16 kHz mono 16-bit WAV
(`ffmpeg -i in.m4a -ar 16000 -ac 1 out.wav`).

```bash
cd tools/dev_engine
dart pub get
dart run bin/dictate_file.dart recording.wav path/to/parakeet-model large-v3-turbo
```

It plays the file at microphone speed and prints the drafts, each heard sentence, the re-check, where the two
engines differ, and timing. Add `--fast` to skip the real-time pacing. Never commit recordings.
