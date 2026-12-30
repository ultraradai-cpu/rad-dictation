# The app: what is built, what was tested, what was not

Written 1 Dec 2026.

## What the app does

1. **Reports.** A list of reports stored on this computer only. Each report has four sections: clinical details,
   technique, findings, impression.
2. **Dictation.** Press Dictate. Draft text for the sentence being spoken shows at the bottom, written by MedASR.
   At each pause the sentence goes into the chosen section; MedASR then reads the whole sentence for the final text,
   and Parakeet's reading of the same audio is compared with it to flag doubtful words (see `docs/engine-layers.md`).
3. **Review list.** Where the two engines disagree in a way that matters, the sentence is listed on the right.
   Differences in a side, number, unit, negation or look-alike word are marked CHECK and listed first. Clicking a
   sentence selects it in the report.
4. **Typing wins.** A sentence the user has typed into is never changed by the re-check; the re-check is shown as a
   suggestion.
5. **Side remarks.** A short sentence with no medical word ("Thank you please") is kept out of the report and listed,
   with a button to put it back.
6. **Personal words.** Unknown words in the report are offered as chips; one click adds a word to the user's list.
7. **Templates.** Eleven starter normal templates (USG, X-ray, CT, MRI). They are starter text and must be read and
   corrected by the radiologist before use.
8. **Report checks.** Compares the impression with the findings. Run on demand and always before signing.
9. **Sign-off.** Signing shows open review items and check points, records the signer, and locks the report.
   Reopening needs a reason, which is recorded.
10. **Export.** Copy as plain text (for RIS, PACS, Word) or save an RTF file for Word.
11. **Microphone.** Choose which microphone to use (or the Windows default), and run an 8-second test: 2 seconds of
    silence, then a sentence read aloud. The app reports if the voice is too quiet, distorting, or too close to the room
    noise, and shows what the speech model heard. The choice is remembered.
12. **Storage.** Every change is written to disk as it happens, encrypted with AES-256-GCM. The key is kept in the
    operating system's protected storage (Windows Credential Manager). Nothing is sent over the network; the only
    network use is the one-time model download.

## What was tested, and how

| What | How | Result |
|---|---|---|
| Core logic | 160 unit tests (`packages/rad_core`) | pass |
| Report checks | 44 unit tests; all flags on 160 blind test reports compared with the Python prototype | pass; identical |
| Speech engine package | 4 unit tests (no model loaded) | pass |
| App screens | 6 screen tests with scripted engines: typing and encrypted save, dictation, sections, templates, checks, sign-off | pass |
| Microphone test logic | 8 tests on made-up sound: fine, silent, too quiet, distorting, noisy; remembered choice | pass |
| Whole app with the real models | Linux build, one 98-second recorded dictation fed in place of the microphone at real speed | pass: 5 sentences, live text seen, 2 sentences to review, 1 side remark kept out, no engine failure |
| Windows build | Built on GitHub's Windows machine | builds |

## What was NOT tested

- **The microphone picker and test screen have not been run with a real microphone.** Only the judging of the sound
  was tested, on made-up sound; listing and selecting devices needs Windows.
- **The Windows app has not been run.** It compiles on Windows; nobody has started it, used a microphone with it, or
  downloaded the models through it. The microphone path and the Windows key storage are the two parts that have never
  run anywhere, because the Linux test replaced both.
- **Accuracy on real voices is not measured.** There is still no corrected transcript to score against.
- **Speed on an ordinary Windows PC is not measured.** The 1 to 1.5 second wait was measured on a 4-core Linux machine.
- **The report checks miss errors.** On the four blind sets they caught 28/28, 24/28, 24/28 and 20/28 seeded errors and
  flagged up to 2 of 12 clean reports. They are an aid, not a safety net.

## Known gaps

- MedASR may only be shipped under Google's Health AI Developer Foundations terms; a lawyer has not confirmed this.
  The app asks the user to accept the terms before downloading it.
- The RadLex licence text is not yet bundled (see `apps/rad_dictation/assets/lexicon/NOTICE.md`).
- No installer and no code signing: Windows will warn about an unknown publisher.
- The report has no patient or study fields yet, and there is no RIS/PACS link beyond copy and paste.
- A side remark inside a dictated sentence is not caught.
- After an undo, the app stops auto-correcting earlier sentences (it can no longer be sure where they are).
- No small checker model yet; training was deferred.
- Android and iOS: the core and engine packages are portable, but no mobile app exists.

## Added 2 Dec 2026: redesign, corrections, floating mode

- **Report screen redesigned.** Dark and light colour schemes with a switch; one continuous report; doubtful words marked
  in the text; "Use the other" and "Correct as written" on each doubt.
- **Dictate at the cursor or over a selection.** A selected word is replaced by what is dictated.
- **Remembered corrections.** After a word is replaced by voice or typing the app asks whether to always make that
  correction. Stored encrypted. Sides, numbers, units, negations and look-alike words can never be remembered.
- **Floating mode ("Dictate into another program").** A small always-on-top window in four layouts (pill, bar, side panel,
  bottom strip). Each sentence is typed into the other program as keystrokes after the re-check; the text is also kept
  in an encrypted report here.

Tested: 177 core tests, 25 app tests (floating mode against a stand-in for the other program), and a Linux run of the
new screen with pictures taken.

**Not tested: everything Windows-specific in floating mode.** Staying on top, not taking the keyboard from the other
program, finding the target window and sending keystrokes are written against the Windows interface without ever
having run. Expect the first trial to show faults. Programs running as administrator will not accept keystrokes from
an app that is not.

## Layout and display check (3 Dec 2026)

`apps/rad_dictation/test/layout_stress_test.dart` renders every screen and every floating-window state at six window
sizes (1000x620 up to 1920x1040, which covers full HD at 100%, 125% and 150% scaling), at text size 100% and 130%,
in light and dark, with long names, long study titles, 30 reports and many words to check. It fails on any part of a
screen that does not fit, on a floating window that goes off the screen, and on anything in the floating window that
would pop up (a tip, menu, list or message would be cut off by the small window). Text is measured with Liberation
Sans, which has Arial's letter widths.

Result: 372 combinations, 0 problems, after these fixes:
- The report screen's top bar ran 278 pixels off a 1024-wide window, hiding Sign/Reopen. On narrow windows Copy and the
  colour switch now move into the menu and a long signer's name is shortened.
- The floating window's tips and menu were cut off on Windows (found by the founder). The menu now opens inside the
  window; the floating window has no tips.
- The floating window always opened on the main monitor; it now opens on the monitor the app is on.
- Floating mode left the main window shrinkable to 200x60, and the main window had no minimum. Minimum now 1000x620.
- The floating window could be resized by its edges; it no longer can.

Colour contrast: 36 text/background pairs in both schemes, all at least 4.5:1 (lowest 5.3:1).

Not covered: real Windows behaviour (multiple monitors with different scaling, focus after typing into another
program, programs running as administrator), and screens below 1000x620.
