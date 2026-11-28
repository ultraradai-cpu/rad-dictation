# Design decisions

Decisions that shape the code. Add a dated line when one changes.

- **Shared core in Dart, app in Flutter.** One codebase for Windows, Android and iOS.
- **The report is the result of replaying its events.** Edits are never applied in place without an event. This gives undo, a full history, and room for new input sources.
- **The event log is append-only.** Undo and redo are events too, so the log shows what the user actually did.
- **Autosave is a journal, not a periodic snapshot.** Each event is appended and flushed to disk as it happens. After a crash, the report is rebuilt from the journal; a half-written last line is ignored.
- **Storage is plain files for now.** Encryption at rest is required before any real patient data is stored and is not implemented yet.
- **The formatter is rules only.** No language model. Each rule has tests.
- **Self-corrections ("sorry, sorry") are marked, not deleted.** Automatic deletion could remove a real finding.
- **Two engines are merged, not ranked.** Where they differ, a real word beats a non-word; a difference touching a side, number, unit, negation or look-alike word is never settled silently; different medical terms are flagged for review. (26 Nov 2026)
- **The core holds no word list.** The app supplies a medical list and an ordinary-English list through the `Lexicon` interface. RadLex is the planned medical base (its licence allows commercial use and its licence text must ship). (26 Nov 2026)
- **Release 1 covers all modalities**, not ultrasound only. Founder's decision, 26 Nov 2026.
- **Training the small report-checking model is deferred.** The dictation app comes first. Founder's decision, 26 Nov 2026.
- **A short pause ends a part, a long pause ends a sentence.** The re-check reads whole sentences (parts joined across pauses under 1.8 s, capped at 25 s). Parts that are only noise or hesitation sounds are dropped. (27 Nov 2026)
- **Phrase heads that are not everyday words expect a known continuation.** A difference after "ligamentum" that completes no known phrase is flagged even if one engine wrote real words. (27 Nov 2026)

## Personal word list (28 Nov 2026)

- Each radiologist has their own word list on top of the shipped vocabulary (`personal_words.dart`).
  Terms are one word or a phrase.
- Stored as a journal file: every add and remove is appended and flushed, with the time. A half-written
  last line is ignored on loading; damage elsewhere is reported.
- A new term takes effect on the next sentence.
- A personal word only stops a correct word being flagged as unknown. It never lowers a critical flag,
  because sides, numbers, units, negations and look-alike pairs are checked before any word list.
- `unknownWords(text, lexicon)` gives the app the words to offer as "add to my words" once the user
  has accepted a sentence. Words are only added by the user, never automatically.
- Not done yet: the file is not encrypted; the list is not yet fed to the speech engines as a hint.

Effect on the two test clips with "thecal" and "hydroureteronephrosis" added: flags 3 -> 2 on the
cervical spine clip (1 of 5 sentences still needs review), 9 -> 8 on the abdomen clip (6 of 7).
