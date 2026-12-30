# Head-to-head test: Contrast Vaani against Augnito

One dictation, heard by both programs at once. Windows lets several programs listen to the
same microphone, so both get exactly the same speech, in the same room, at the same moment.

## What you need
- The PC with your Zebronics Klarity set as the Windows default microphone.
- Contrast Vaani (latest build) with its speech models installed.
- Augnito open and signed in (a trial or demo account), with its editor ready.
- Windows Sound Recorder (optional, but please do it: the recording lets us re-test later
  without you dictating again).
- The printed script: `script.pdf`. Synthetic reports only; no patient data, because
  Augnito sends audio to its servers.

## Steps
1. Quiet room, microphone at the usual distance. Close other programs that use the microphone.
2. Start Sound Recorder and press Record.
3. In Contrast Vaani: New report, then press the microphone button. Leave it running.
4. Switch to Augnito, click into its editor and start its microphone.
5. Check both are listening: say "testing" and see the word appear in both. Delete it in both
   before you start reading.
6. Read the three reports in `script.pdf` at your normal reporting speed, with a short pause
   after each sentence. **Do not say punctuation** ("full stop", "comma", "next line"), and do
   not correct anything while dictating.
7. Stop Augnito, stop Contrast Vaani, stop Sound Recorder.
8. Augnito: select all the text, copy, paste into Notepad, save as `augnito.txt`.
9. Contrast Vaani: Copy to RIS, paste into Notepad, save as `vaani.txt`.
10. Also write down how many sentences Contrast Vaani flagged for checking.
11. Send me `augnito.txt`, `vaani.txt` and the recording.

If one program hears nothing while the other is running (some programs take the microphone
for themselves), read the script twice instead: once into each, in the order Augnito then
Contrast Vaani, and note that you did.

## Scoring
    python3 score_h2h.py script.json Augnito=augnito.txt "Contrast Vaani"=vaani.txt

Both outputs are marked the same way: punctuation and capitals ignored; "16.2" and "sixteen
point two", "mm" and "millimetres", British and American spelling count as the same. For each
sentence it checks every side, number, unit, negation, look-alike word (hyper/hypoechoic,
traversing/exiting, ...) and medical term, and any side, number or negation that was added.

## Fairness notes
- Defaults on both: no custom words added to either program before the test.
- No spoken punctuation, because Contrast Vaani has no voice commands yet. Augnito's support
  for "full stop" and similar is not tested here; that is a separate comparison.
- Check Augnito's trial terms before sharing any result outside the team; many software terms
  restrict publishing comparisons.
