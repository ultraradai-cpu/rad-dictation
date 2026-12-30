# Full audit of the Windows app (3 Dec 2026)

Method: the 21 audit types of the `audit-types` skill, plus the attack-the-assumption method on what the product takes
for granted. Every finding below was shown by running something (a test, a probe, a measurement), not only by reading,
unless it says "read only". Tests that encode the findings: `apps/rad_dictation/test/audit_test.dart` and
`apps/rad_dictation/test/layout_stress_test.dart`.

## What was audited (the denominator)

- Screens: home, report, speech models, microphone, my words, recovery key, start-problem screen, floating window
  (4 layouts x ready / layout list / after dictation / words to check).
- Pop-ups: sign dialog, reopen dialog, 2 menus on the report and home screens, template menu, sex list, messages.
- Data written: report journals, my-words journal, corrections journal (all AES-256-GCM), key check file, settings
  file (plain, no patient data), app lock file, models, "Save for Word" files (plain), clipboard.
- Actions that change data: 19 (create, edit, undo, redo, sign, reopen, template, aside, add/remove word, add/remove
  correction, settings).

## Findings

| # | Type | Finding (how it was shown) | Severity | Status |
|---|---|---|---|---|
| 1 | Concurrency | Nothing stopped the app running twice. A probe edited one report from two copies: the report became permanently unreadable ("damaged at line 3"). | High | Fixed: one copy per data folder (file lock); a second copy shows "already open" |
| 2 | Lifecycle / data loss | The encryption key lived only in Windows' credential store. With it missing (Windows reset, new PC), the app made a new key and then could not start; every report was lost with no recovery. | High | Fixed: a missing key is never replaced while data exists; a recovery key can be shown, saved, and entered on the locked screen; a key-check file tells "wrong key" from "damage" |
| 3 | Failed states | A damaged my-words file stopped the whole app from starting, locking out every report. | High | Fixed: a damaged side file is set aside (kept as `.damaged-<time>`), the app opens, and the home screen says so |
| 4 | Interface (layout) | Report top bar ran 278 px off a 1024-wide window, hiding Sign/Reopen. Floating-window tip and menu cut off on Windows. | High | Fixed earlier today (see app.md, layout check) |
| 5 | Supply chain / integrity | Downloaded speech models were not checked. | Medium | Fixed: exact size and SHA-256 pinned; the downloads were confirmed identical to the files every test used |
| 6 | Performance | With 1,000 reports, every return to the home screen took 1.3-1.5 s (all reports decrypted again). | Medium | Fixed: summaries reused until a file changes; 13 ms after an edit. First opening after start is still 1.2-1.3 s |
| 7 | Workflow | Reports dictated into another program showed as unsigned drafts forever, inflating "not signed". | Medium | Fixed: shown as "Typed into another program", not counted as drafts |
| 8 | Lifecycle | Every "New report" left a file even if nothing was written, cluttering the list. | Low | Fixed: a report left empty is removed |
| 9 | Copy | 11 places showed raw technical errors (e.g. "pactl ... connection refused"). | Low | Fixed: plain instruction first, technical text behind "Show details" |
| 10 | Accessibility | Floating window's menu and drag grip had no name for a screen reader; no keyboard way to start dictation. | Low | Fixed: names added; F2 starts and stops dictation on the report screen |
| 11 | Display | Floating window always used the main monitor; main window had no minimum size; floating window resizable. | Medium | Fixed earlier today |

## Fixed after the audit (same day): the items that were left open

Two needed a decision; the safe default was taken and can be changed.

| Type | Finding | What was done |
|---|---|---|
| Authorization | Anyone at the PC could sign as any name and reopen a signed report. | Decision taken: one radiologist per PC. The signing name is set once ("Signing and recovery") and filled in; an optional 4-8 digit PIN is required to sign and to reopen. The PIN is stored only as a salted PBKDF2 hash (60,000 rounds). It keeps others at a shared workstation from signing in that name; it does not stop someone who can change the app's files. |
| Data exposure | "Save for Word" files and the clipboard are not encrypted. | Copied reports are cleared from the clipboard after 2 minutes unless something else was copied since. "Save for Word" says the copy is not encrypted. |
| Lifecycle / data rights | No way to delete a report. | Decision taken: unsigned drafts can be deleted after a confirmation; signed reports cannot (medical record). |
| Parity | The floating window ran no report checks. | The same impression-against-findings checks run on the text typed so far, and their points appear in the "to check" list. |
| Performance | First opening of the list read every report before showing anything. | Reports are read newest first in batches of 150; today's reports show at once and older ones follow. |
| Search | Reports could not be found by date. | Dates are searchable as "3 Dec 2026", "03-12-2026", "03/12/2026", "Today", "Yesterday". |

Tests: `apps/rad_dictation/test/fixes_test.dart` (6 tests). All app tests now measure text with Arial's letter widths
(`test/real_fonts.dart`), as the layout check does.

## Still open

| Type | Finding | Why |
|---|---|---|
| Concurrency (Windows) | The one-copy guard is tested on Linux; Windows file locking must be confirmed on Windows. | Needs Windows |
| Authorization | Several radiologists sharing one PC would share words, corrections and one signing name. | Profiles are a larger feature; first find out how common shared PCs are (assumption table below) |

## What held up

- Journal crash recovery: a half-written last line is dropped and nothing earlier is lost (core tests).
- Tampering: changed, swapped or moved encrypted lines are refused (core tests).
- Critical words: no word list or remembered correction can hide a side, number, unit, negation or look-alike change
  (core and app tests).
- Routing: every screen is reachable from the home screen or the report screen; nothing is orphaned (read).
- Colour contrast: 36 text/background pairs, all at least 4.5:1.
- Layout: 372 combinations of screen, size, text size and scheme, 0 problems.

## Not applicable

Server API contracts, paywalls, rate limiting and notifications: the app has no server, payments or messages.

## Assumptions behind "it works" (attack-the-assumption)

| Assumption | Route if false | Cheap test | Pass | Fail |
|---|---|---|---|---|
| One radiologist per PC | Profiles: words, corrections and signature per person | Ask 5 centres how many people report on one PC | Most say one | Shared PCs are common: build profiles before launch |
| Typing into the PACS works | Paste instead of typing; or the PACS's own dictation box | Dictate 10 sentences into Word and two real PACS on Windows | All 10 appear, cursor stays | Any lost or the cursor jumps |
| The PACS is not running as administrator | Offer "run as administrator" for Vaani | Check the PACS process on 3 workstations | Not elevated | Elevated: typing is blocked by Windows |
| Hospital networks allow the 600 MB download | Offline copy from USB (already documented) | Download at one hospital | Completes | Blocked: ship a USB/zip installer |
| MedASR is accurate on Indian voices | Fine-tune on the radiologist's corrected text | Score the three corrected clips (still awaited) | Few critical errors | Many: fine-tuning first |
| The Windows key store survives | Recovery key (now built) | Reset a test Windows account and restore | Reports open with the key | Anything lost |
| Radiologists will save the recovery key | Print it on first run; ask before the first signature | Watch 3 people set up | They save it | They skip it: make it a set-up step |

## How to repeat

```bash
cd apps/rad_dictation
flutter test                                   # includes audit_test.dart and the layout check
cd ../../packages/rad_core && dart test
```

---

# Audit of the engine-layer rebuild (30 Dec 2026)

Scope: MedASR live and final text, Parakeet second opinion read part by part
(`two_pass.dart`), the merge fixes (`merge.dart`), `medical_extra.txt`, and the app wiring
(`report_page.dart`, `float_page.dart`, `models.dart`, `services.dart`). Build 52697802167
(commit d663239) contained the faults below; they are fixed after it.

## Method and denominator
- 14 hand-made probes of meaning changes that must be flagged.
- A mutation sweep: 200 meaning changes (side swap, number changed, decimal point added,
  number split, negation removed or added, look-alike swap) made to 20 true sentences, each
  merged against Parakeet's real output for synthetic speech of the same sentence in four
  conditions. Now a permanent test (`packages/rad_core/test/merge_sweep_test.dart`). The new
  tests were run against the shipped code and fail there (11 failures), so they can fail.
- 80-sentence re-score of every engine combination; 10-sentence real-time dictation.

## Findings
| # | Severity | Finding | Fixed |
|---|---|---|---|
| 1 | Critical | The "same letters" rule hid meaning changes: "1.5 cm" / "15 cm", "2 3 cm" / "23 cm", "C5 6" / "C56", "no dular" / "nodular" were accepted with no flag. | Numbers, negations, units and look-alike words must match exactly before the rule applies. |
| 2 | Critical | Joining split words could swallow a negation ("no des" -> "nodes"). | A negation is never joined. |
| 3 | High | The garbled-word rule could pass a side that only one engine heard ("the renalpelvis" / "the right renal pelvis" passed by letter similarity alone). | The other engine must have written something resembling the side word itself. |
| 4 | High | "bilateral" / "unilateral" was not a look-alike pair, so the change was only a review flag (4 of 200 sweep misses). Older than this rebuild. | Added to the critical pairs. |
| 5 | Medium | If the second-opinion engine failed, sentences showed no flags, as if checked. | Reported in both windows: "The second check failed for N sentences ... read them carefully." |
| 6 | Low | README, app description and controller comments still called Parakeet the draft engine. | Updated. |

## What held up
- Sweep after fixes: 0 of 200 meaning changes unflagged, in all four conditions.
- 80-sentence scores unchanged by the safety fixes: 0.7 errors per 100 words, 1.5 key terms
  missed, 10 sentences flagged, 2 wrong and unflagged.
- Real-time 10-sentence dictation: 10 of 10 sentences with every key term right, no flags,
  0.8 s mean wait after a pause (worst 1.0 s).
- Report window and floating window use the same controller wiring.
- The engine queue: live drafts never queue more than one, so the re-check waits behind at
  most one draft.

## Not verified
- Any real voice; all audio is synthetic.
- Speed on PCs with 2 cores or no AVX2: each engine gets half the cores; untested there.
- The rules were tuned on the same 20 sentences the sweep uses; a fresh set must confirm them.
