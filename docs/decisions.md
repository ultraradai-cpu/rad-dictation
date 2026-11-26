# Design decisions

Decisions that shape the code. Add a dated line when one changes.

- **Shared core in Dart, app in Flutter.** One codebase for Windows, Android and iOS.
- **The report is the result of replaying its events.** Edits are never applied in place without an event. This gives undo, a full history, and room for new input sources.
- **The event log is append-only.** Undo and redo are events too, so the log shows what the user actually did.
- **Autosave is a journal, not a periodic snapshot.** Each event is appended and flushed to disk as it happens. After a crash, the report is rebuilt from the journal; a half-written last line is ignored.
- **Storage is plain files for now.** Encryption at rest is required before any real patient data is stored and is not implemented yet.
- **The formatter is rules only.** No language model. Each rule has tests.
- **Self-corrections ("sorry, sorry") are marked, not deleted.** Automatic deletion could remove a real finding.
