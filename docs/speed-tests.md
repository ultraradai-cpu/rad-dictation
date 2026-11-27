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

In progress.
