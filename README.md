# rad-dictation

Offline radiology dictation and report checking. Windows first; Android and iOS later on the same core.

Status: early. This repository currently holds the shared core only. There is no app yet.

## Layout

| Path | What it is |
|---|---|
| `packages/rad_core` | Pure Dart core shared by every platform: the dictation formatter, the report model with its edit history, and the report store with autosave and crash recovery. No AI model and no UI inside; it is tested without a microphone. |
| `docs/` | Short notes on design decisions. |

Planned next: the speech engine interface, the Flutter app for Windows, and the report checks.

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
