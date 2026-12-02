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

## Still open (not fixed, decision or Windows needed)

| Type | Finding | Why not fixed now |
|---|---|---|
| Authorization | Anyone at the PC can sign as any name, and reopen a signed report. | Needs a decision: one user per PC, or profiles with a PIN |
| Data exposure | "Save for Word" files in Documents and anything copied to the clipboard are not encrypted. | By design for the workflow; the radiologist should know. Could warn on first save |
| Lifecycle / data rights | No way to delete a report that has content, signed or not. | Needs a decision on retention (DPDP Act, medico-legal record keeping) |
| Parity | The floating window runs no report checks, offers no corrections and cannot sign. | By design for now; checks could run on the typed text |
| Performance | First opening of the list after starting is about 1.3 s per 1,000 reports. | Could move to the background; low priority until real volumes are known |
| Concurrency (Windows) | The file lock is tested on Linux; Windows file locking behaves differently and must be tried there. | Needs Windows |
| Search | Reports cannot be found by date. | Low |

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
