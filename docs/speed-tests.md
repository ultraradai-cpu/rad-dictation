# Speed tests for the re-check

Date: 27 Nov 2026. The first real run showed the re-check far too slow on a shared CPU. These tests attack the
assumptions behind that. All on 4 CPU cores, no GPU, Parakeet 0.6B int8 as the fast engine. One clip or three
clips per test; treat the numbers as first readings.

## Test 1: re-check only where two fast models disagree

Idea: run a second fast model (Whisper small.en with a prompt) at each pause and send a sentence to the large model
only if the merge flags something that matters.

| Clip | Sentences | Flagged by the merge |
|---|---|---|
| Ultrasound abdomen | 2 | 2 |
| CT abdomen | 7 | 7 |
| CT cervical spine | 5 | 3 |

Result: 12 of 14 sentences would still go to the large model. Now that parts are joined, sentences run 10 to 25
seconds and nearly always contain at least one flagged difference. **Does not work at sentence level.** Next
variant: send only the few seconds around each flagged word.

## Test 2: re-check while speaking, or only at the end

The 98-second CT cervical spine clip at microphone speed, re-check engine Whisper large-v3-turbo int8.
`--recheck=end` holds every re-check until the recording has finished.

| | Re-check while speaking | Re-check only at the end |
|---|---|---|
| Draft refresh, mean | 0.45 s | 0.35 s |
| Draft updates shown | 156 | 190 |
| Large model time per sentence, mean | 10.5 s | 5.6 s |
| Pause to re-checked text, mean (worst) | 14.2 s (21.5 s) | not applicable |
| Everything re-checked after the recording ends | 11.6 s | 28.2 s |

Result: the two engines compete for the CPU. Holding the re-check to the end gives smoother live text and nearly
halves the large model's time per sentence, at the cost of a wait of about 28 seconds at sign-off for a 98-second
dictation. With concurrent re-checks, grouping parts into sentences cut the mean wait from 23.7 s (first run) to
14.2 s; the target is 1 to 3 s.

On a CPU-only machine the realistic choice is between corrections arriving 10 to 20 seconds behind the speaker and
a sign-off pass. A graphics card for the re-check is untested and should change this.

## Test 3: a faster engine for the re-check

Six engines on 80 synthetic-voice clips of 40 blind radiology sentences (240 critical terms), 4 CPU cores, int8.

| Engine | Word error rate | Critical terms missed (of 240) | Speed against real time |
|---|---|---|---|
| MedASR (Google, medical, 105M parameters) | 2.9% | 10 | 50x |
| Whisper large-v3-turbo with prompt (current re-check) | 4.1% | 22 | 1.7x |
| Parakeet 0.6B v2 (current fast engine) | 4.7% | 33 | 12.7x |
| Parakeet 0.6B v3 | 5.7% | 41 | 13.1x |
| Canary 180M flash | 8.5% | 77 | 9.4x |
| Whisper distil-large-v3 with prompt | 8.6% | 70 | 1.9x |

MedASR was both the most accurate and by far the fastest. It was then run on the founder's three real dictation
clips (unscored; no corrected transcripts yet): 98 s of audio in 2.4 s, 195 s in 4.5 s, 60 s in 1.5 s, about 42x
real time. Reading the output, it got right the terms the other engines kept missing on the same audio:
"ligamentum flavum", "lordotic", "subchondral sclerosis", "endplate osteophytes", "thecal sac", "mid ureter",
"bowel wall", "ileocecal junction", "nonenhancement", "mesenteric", "omental fat herniation", "echogenicity". It
also writes punctuation, joins spinal levels ("C4-C5") and emits section tags such as [FINDINGS] and [IMPRESSIONS].

Faults seen: occasional garbled words ("neEckK", "Gal ladder", "inwoalled"), "[unintelligible]" at the start of
one clip, hesitation sounds kept as "uh", and side remarks still transcribed.

**What this changes, if it holds up.** At about 40x real time on a plain CPU, a 20-second sentence is re-checked in
about half a second, which meets the 1 to 3 second target without a graphics card. MedASR could be the re-check
engine, or the main engine with Parakeet as the second opinion.

**Before relying on it:**

- **Licence.** The model is under Google's Health AI Developer Foundations Terms of Use, not an open-source
  licence. The terms appear to allow bundling in a paid product under conditions; see `medasr-licence-notes.md`.
  A lawyer must confirm.
- **Real accuracy.** Nothing here is scored on real speech. The founder's corrected transcripts are needed.
- **Vocabulary prompt.** It takes no prompt; personal vocabulary would have to come from fine-tuning or the
  correction layer.
- **Its tags and garbled words** need handling before text reaches the report.

Not available for download in this speech library, so not tested: Parakeet 1.1B and Canary 1B.

## MedASR as the re-check engine, full controller at microphone speed (27 Nov 2026)

Set-up: Parakeet TDT 0.6B v2 as the fast engine, Google MedASR (sherpa-onnx int8 export) as the
re-check engine, both on the same 4 CPU cores, no GPU. Audio fed at real speed. Word lists: RadLex
words and phrases plus general English.

| Clip | Length | Sentences | Fast engine (mean / worst) | Re-check engine (mean / worst) | Wait from pause to re-checked text (mean / worst) |
|---|---|---|---|---|---|
| CT cervical spine | 98 s | 5 | 0.36 s / 1.44 s | 0.82 s / 2.07 s | 1.0 s / 2.1 s |
| CT abdomen | 195 s | 7 | 0.41 s / 1.44 s | 1.39 s / 2.13 s | 1.4 s / 2.1 s |

With Whisper large-v3-turbo as the re-check engine on the same machine the mean wait was 14 s.

What this does and does not show:

- The 1 to 3 second target for re-checked text is met on a plain CPU on these two clips.
- No accuracy figure yet. The clips have no corrected transcript, so the merged text was only read, not scored.
- New false "critical" flags: MedASR writes "C4-C5" and Parakeet writes "C4, C5". The merge treats
  these as a difference in a number. All 7 sentences of the abdomen clip were flagged for review.
- Side remarks are still transcribed ("Thank you please").
- MedASR may only be shipped under Google's Health AI Developer Foundations terms; see
  `medasr-licence-notes.md`. A lawyer has not confirmed this.

How to repeat: `dart run bin/dictate_file.dart <clip.wav> <parakeet_dir> medasr:<medasr_dir> --medical=... --english=... --phrases=...`

### After the merge fix for equal spellings (same day)

The merge now treats "8" and "eight", "centimeters" and "cm", "C4-C5" and "C4, C5", and "x8" and "x 8"
as the same thing said. A different number, unit or level is still critical (tests added).

| Clip | Critical flags before | Critical flags after | Sentences needing review after |
|---|---|---|---|
| CT cervical spine | 2 | 0 | 3 of 5 |
| CT abdomen | 10 | 4 | 7 of 7 |

The 4 left on the abdomen clip are real disagreements (a number one engine dropped, ilium/ileum,
"mediator" against "mid ureter"). This rule was written after looking at these two clips, so the
counts are not a blind result.

## Fewer review flags, and side remarks (27 Nov 2026)

Two merge rules were added. A difference is now settled without a flag when:

1. one engine completes a known phrase with the word before it ("ligamentum" + "flavum") and the other does not;
2. one engine wrote an everyday word, the other a medical term, and the two are spelt alike
   ("lever" / "liver", "enclave" / "endplate"). The medical term is kept, whichever engine wrote it.

Sides, numbers, units, negations and look-alike pairs are checked first and are always flagged.

Check on 80 synthetic sentences with known true text (Parakeet against MedASR, `bin/merge_eval.dart`):
sentences flagged 25 -> 24; silent decisions that kept wrong wording 4 -> 4 (all four are spacing
differences such as "utero placental"). So the rules did no harm there, and little good: synthetic
voices produce few of these mishearings.

On the two real clips (not blind; the rules were written after reading them):

| Clip | Sentences needing review, before -> after | Flags left |
|---|---|---|
| CT cervical spine | 3 -> 2 of 5 | 3 |
| CT abdomen | 7 -> 6 of 7 | 9 (4 critical) |

Most flags left are real: both engines wrote non-words, a dropped number, ilium/ileum, "head" against
"fat". Two come from words missing from the word list ("thecal", "hydroureteronephrosis").

Side remarks: a re-checked sentence of at most four words with no medical word, number or report word
is marked `likelyAside` ("Thank you please"). The app should show it apart from the report; nothing is
deleted. A remark joined to a dictated sentence ("Hello. without the severe...") is not caught.
