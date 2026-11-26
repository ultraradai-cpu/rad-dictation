# Two-pass controller: first run on real dictation

Date: 26 Nov 2026. One real dictation clip (CT cervical spine, 98 seconds, phone recording, no patient details),
played at microphone speed through `tools/dev_engine`. Fast engine: Parakeet 0.6B int8. Re-check engine: Whisper
large-v3-turbo int8. Both on the same 4 CPU cores, no GPU. One clip, one run; treat every number as a first reading.

## What worked

- The controller ran end to end on real audio: drafts appeared while speaking, each pause produced a heard
  sentence, and every sentence was re-checked.
- Drafts settle as the sentence grows ("CT Next Survivor" became "CT neck cervical spine findings are").
- The re-check fixed real errors: "odotic" to "lordotic", "scenosis" to "stenosis",
  "spondylolesthesis" to "spondylolisthesis".

## What did not work

| Problem | Measured | Target |
|---|---|---|
| Re-check is far too slow on a shared CPU | mean 23.7 s from pause to re-checked text, worst 39.2 s | 1 to 3 s |
| Re-check engine alone | mean 7.5 s per sentence, worst 12.6 s | - |
| Fast engine while re-checks run | mean 0.55 s per draft, worst 2.45 s | under 0.5 s |
| Almost every sentence was flagged | 14 of 15 | only real disagreements |
| Pauses split sentences | 15 fragments for about 6 spoken sentences | one per sentence |

- **Speed.** The two engines compete for the same cores, re-checks queue behind each other, and Whisper pads every
  fragment to 30 seconds. A GPU for the re-check, or a faster re-check engine, is needed; on CPU alone the design
  as built does not meet its target.
- **Flags.** Any word difference flagged the sentence, including "uh" against nothing. Hesitation sounds are now
  ignored (fixed after this run). The larger fix is to flag only differences that matter: critical words, numbers,
  negations, and medical terms.
- **Splitting.** A 700 ms pause is common in the middle of a dictated sentence. Fragments also make Whisper worse,
  because it loses context.
- **Noise read as speech.** Room noise before the dictation became "Um" and "Mm-hmm" sentences.
- **The re-check is not always better.** Whisper wrote "light exclerotic" where Parakeet had "lytic sclerotic", and
  "thecal sick" for thecal sac. Replacing the heard text with the re-check is the wrong rule; the two should be
  merged word by word, as the earlier merge experiment suggested.
- **Side remarks** to someone in the room were transcribed as report text.

## Changes this points to

1. Merge the two engines' text instead of replacing one with the other.
2. Flag by importance, not by any difference.
3. Join fragments: re-check on a longer window (the whole sentence across short pauses), and raise or adapt the pause length.
4. Run the re-check on a GPU where there is one; measure on the founder's PC before deciding the CPU-only design.
5. Add a better voice detector so noise does not open a sentence.

## After adding the word-by-word merge (same clip, same day)

The controller now merges the two engines' text instead of replacing one with the other, and grades each difference.
Word lists for this run: RadLex words as the medical list and a general English frequency list. Neither is in the
repository.

| | Before | With the merge |
|---|---|---|
| Sentences flagged | 14 of 15 (any difference) | 6 of 15 |
| Of those, with a critical difference (side, number, unit, negation, look-alike) | not separated | 1: one engine heard "C6" and the other did not |

A first merged run showed 2 critical flags; one was a formatting artefact ("C5C6" against "C5, C6"), fixed before the figures above.

What the merge got right: it kept the fast engine's "lytic sclerotic" over the re-check's "light exclerotic", took
the re-check's "lordotic" and "osseous central canal stenosis", and dropped the hesitation sounds.

What it got wrong, silently: where the fast engine wrote real but wrong words and the re-check wrote a non-word,
the real words won with no flag. "Ligamentum flavor and" beat "flavan"; the truth was "flavum". A wrong phrase made
of ordinary words is the merge's blind spot. It needs either a radiology phrase list ("ligamentum flavum") or a
flag whenever the two engines differ next to a medical term.

Still open from the first run: speed on a shared CPU, sentence splitting, noise and side remarks read as speech.
