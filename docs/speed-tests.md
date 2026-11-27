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
  licence. Whether it may be bundled in a paid product, and under what clinical-use conditions, must be read from
  the terms and confirmed by a lawyer. Being checked.
- **Real accuracy.** Nothing here is scored on real speech. The founder's corrected transcripts are needed.
- **Vocabulary prompt.** It takes no prompt; personal vocabulary would have to come from fine-tuning or the
  correction layer.
- **Its tags and garbled words** need handling before text reaches the report.

Not available for download in this speech library, so not tested: Parakeet 1.1B and Canary 1B.
