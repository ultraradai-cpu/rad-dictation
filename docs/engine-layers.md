# Which engine for which layer (30 Dec 2026)

Test: 20 radiology sentences (USG, CT spine, CT abdomen), synthetic speech in four conditions:
Indian-English voice clean, the same with room noise (12 dB below speech), the same 25% faster,
and a US voice. 80 clips. Key terms: 79 per condition (medical words, sides, numbers, negations).
Final texts merged with the app's own `mergeTranscripts`. 4-core CPU, no GPU.

Synthetic voices are cleaner than real dictation. These numbers rank the engines; they do not
predict accuracy on a radiologist's real voice.

## Single engines (average of the four conditions)

| Engine | Errors per 100 words | Key terms missed of 79 | Size |
|---|---|---|---|
| MedASR (CTC int8) | 1.5 | 2.5 | 153 MB |
| Parakeet TDT 0.6B v2 int8 | 7.8 | 14.0 | 631 MB |
| TinyASR en-es-it-pt, full pass, template text as context | 17.5 | 28.0 | 37 MB |
| TinyASR, live mode, template context | 17.5 | 27.5 | 37 MB |
| TinyASR, no context | 17.9 | 29.0 | 37 MB |
| TinyASR, 60 KB medical word list as context | 18.7 | 29.2 | 37 MB |

Context: the template text helps TinyASR slightly; a large word list makes it worse.

## Cost as a live layer (re-decoding every 0.4 s, or TinyASR's own streaming)

| Engine | Cost per second of speech |
|---|---|
| MedASR | 0.24 s wall time |
| Parakeet | 0.82 s wall time |
| TinyASR live | 0.6 s CPU time summed over threads (not directly comparable) |
| TinyASR full pass after a pause | 0.04 s CPU time |

## Second layer combinations (80 sentences)

"Unflagged wrong": a key term is wrong in the final text and the sentence carries no flag.

| Combination | Errors per 100 words | Key missed | Sentences flagged | Unflagged wrong |
|---|---|---|---|---|
| MedASR alone | 1.5 | 2.5 | 0 | 10 |
| Parakeet + MedASR (current app) | 1.2 | 2.2 | 26 | 5 |
| TinyASR + MedASR | 1.2 | 2.2 | 46 | 2 |
| Parakeet + TinyASR + MedASR, flag if either disagrees | 1.2 | 2.2 | 47 | 2 |
| Parakeet + MedASR, flag only if both drafts disagree | 1.2 | 2.2 | 25 | 5 |
| MedASR + Parakeet, roles swapped | 3.9 | 5.5 | 26 | 5 |
| Parakeet + TinyASR, no MedASR | 10.8 | 15.0 | 48 | 9 |

Critical flags: Parakeet as second opinion 12 of 80 sentences, TinyASR 28 of 80.

Remaining wrong final words: "the cal sac" (thecal sac, never flagged by Parakeet), "cacum",
"pelviic", and "BIRADS three" for TIRADS three (US voice; flagged only with TinyASR).

## After the two merge fixes (same 80 sentences)

Fixes: neighbouring words that together form a medical term are joined ("the cal sac" ->
"thecal sac"); the same thing written differently is no longer a difference ("9mm" / "9 mm",
"18 by 14" / "18 x 14", "echo texture" / "echotexture", "disk" / "disc", British / American
spelling); a garbled spelling of a look-alike word is not critical when it clearly starts like
the kept word ("hyperkoic" -> hyperechoic), but stays critical when it starts like the other
of the pair ("hypoitoic"); no phrase-continuation flag after a number, or when the kept words
are all medical terms. A small list of missing radiology words was added
(`apps/rad_dictation/assets/lexicon/medical_extra.txt`).

| Combination | Errors per 100 words | Key missed | Sentences flagged | Unflagged wrong |
|---|---|---|---|---|
| MedASR alone | 1.5 | 2.5 | 0 | 10 |
| **Parakeet + MedASR** | **0.7** | **1.5** | **10** | **2** |
| TinyASR + MedASR | 1.2 | 2.2 | 13 | 3 |
| Parakeet + TinyASR + MedASR, flag if either disagrees | 0.7 | 1.5 | 19 | 1 |

The rules were written after looking at these sentences, so these figures are optimistic;
a fresh set (or real dictation) must confirm them.

With the fixes, Parakeet is a better second opinion than TinyASR. TinyASR was not added.

## The layers now in the app

- Live text while speaking: MedASR, re-reading the growing sentence.
- Final text: MedASR over the whole sentence.
- Second opinion: Parakeet, reading each part as it ends (so little is left at the pause);
  its text is merged with MedASR's to flag doubtful words.

10-sentence dictation (77 s of speech, room noise), played in real time on 4 cores:

| Layers | Live-text cost per call | Wait after a pause | Final sentences right | Flags |
|---|---|---|---|---|
| Before: Parakeet live, MedASR re-check | 0.40 s | 0.4 s | 9 of 10 | 1 |
| Now: MedASR live and final, Parakeet second opinion | 0.15 s | 0.8 s | 10 of 10 | 0 |

## Earlier conclusions (before the fixes)
1. MedASR must decide the final text. Swapping roles or leaving it out multiplies errors.
2. MedASR is also the best live layer: most accurate and cheapest when re-decoded every 0.4 s.
3. TinyASR is a useful cheap second opinion: it catches more wrong words than Parakeet
   (2 unflagged against 5) but raises about twice as many flags, half of them false alarms.
4. Parakeet adds little once MedASR is live and TinyASR checks: same final text, 631 MB.
5. Cheap merge fix: join neighbouring words when together they form a known medical word
   ("the cal" -> "thecal").
