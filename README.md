# rad-dictation

Offline radiology dictation and report checking. Windows first; Android and iOS later on the same core.

Status: early. This repository holds the shared core and a development tool for testing it with real speech models. There is no app yet.

## Layout

| Path | What it is |
|---|---|
| `packages/rad_core` | Pure Dart core shared by every platform: the dictation formatter, the report model with its edit history, the report store with autosave and crash recovery, the speech engine interface, the pause detector and the two-pass dictation controller. No AI model and no UI inside; it is tested without a microphone. |
| `packages/rad_engine_sherpa` | Placeholder for the product's on-device speech engines. Needs Flutter; not implemented yet. |
| `tools/dev_engine` | Development only, not part of the product. Lets the core drive real speech models through Python so the dictation controller can be run on recorded audio. |
| `docs/` | Design decisions and test notes. |

Planned next: the Flutter app for Windows with an on-device speech engine, and the report checks.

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
