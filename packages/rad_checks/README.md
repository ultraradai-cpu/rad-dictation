# rad_checks

Checks a radiology report for places where the findings and the impression do not agree. Pure Dart, no Flutter, no AI model.

It is rules only: word lists and regular expressions. It compares wording. It does not judge whether a finding is clinically right, and it does not see images. It only flags; it never changes the report.

This is a port of the Python prototype `radtext3.py` (v0.4). The rules were ported as they are, not improved.

## What it checks

| Check | What it flags |
|---|---|
| `laterality` | The impression puts a finding or organ on the left where the findings have it on the right, or the other way round. |
| `negation` | The findings deny something the impression states, or the impression denies something the findings describe. |
| `normal_vs_impression` | The findings call an organ normal and the impression reports something wrong with it. An organ that appears only in the impression gets a note. |
| `measurement` | A size, weight, volume or percentage in the impression that is not in the findings. A cm/mm mix-up is high, a value within 10% is a note, anything else is medium. |
| `sex` | An organ that does not fit the patient's sex. Runs only when the sex is given as `male` or `female`. |
| `lookalike` | "ileum" written among bone words, or "ilium" among bowel words. |

The first four need an impression: the text after the last "Impression" heading. Without one they do not run, and nothing in the result says so.

## Use

```dart
import 'package:rad_checks/rad_checks.dart';

final flags = checkReport(reportText, sex: 'female', vocabulary: vocabulary);
for (final f in flags) {
  print('${f.severity.name} ${f.check}: ${f.message}');
  print(f.evidence); // the sentences that were compared
}
```

`vocabulary` is optional. It is a `CheckVocabulary` built from the RadLex term file (`CheckVocabulary.fromJson(jsonDecode(...))`) and adds organ and finding words the built-in lists do not have. The RadLex data is not in this package, because it has to ship together with its licence text; the app loads it and passes it in. Without it the checks run on their own lists, which is the same as the prototype's v0.3.

Building the vocabulary from the full file took about 2 seconds on the development machine, so build it once and keep it. A report then took 10 to 15 ms.

## Measured results

Four sets of 40 made-up reports each: 28 with one seeded error and 12 with none. No patient data. An error counts as caught when a medium or high flag quotes the phrase that was changed. Python is the prototype (`blind_eval2.py radtext3 <set>`), Dart is this package (`tool/blind_eval.dart`), both with the RadLex vocabulary.

| Set | Seeded errors caught, Python | Dart | Clean reports with no medium/high flag, Python | Dart |
|---|---|---|---|---|
| 1 | 28/28 | 28/28 | 12/12 | 12/12 |
| 2 | 24/28 | 24/28 | 11/12 | 11/12 |
| 3 | 24/28 | 24/28 | 11/12 | 11/12 |
| 4 | 20/28 | 20/28 | 10/12 | 10/12 |

By type of error, the same for Python and Dart:

| Set | wrong side | negation flip | normal vs impression | unit swap | value changed | sex mismatch | ileum/ilium |
|---|---|---|---|---|---|---|---|
| 1 | 6/6 | 6/6 | 5/5 | 3/3 | 3/3 | 3/3 | 2/2 |
| 2 | 6/6 | 3/6 | 4/5 | 3/3 | 3/3 | 3/3 | 2/2 |
| 3 | 4/6 | 4/6 | 5/5 | 3/3 | 3/3 | 3/3 | 2/2 |
| 4 | 5/6 | 4/6 | 1/5 | 3/3 | 2/3 | 3/3 | 2/2 |

Beyond the summary numbers, every flag on all 160 reports (check, severity, message, evidence) is identical between Python and Dart. The same holds with the empty vocabulary against the prototype's v0.3.

To repeat the measurement:

```bash
dart run tool/blind_eval.dart <blind_reports.json> <radlex_vocab.json> [-v]
```

Leave out the vocabulary path to run with the built-in lists only. `--dump` prints every flag as json, for comparing with the prototype report by report. The report sets are not in this repository.

## Known limits

- The scores are on made-up reports with one planted error each. They say nothing yet about real reports. They also drop from set 1 to set 4: on the newest set 8 of 28 errors were missed and 2 of 12 clean reports got a false alarm.
- A check with no flag is not a clean bill. The rules know only the organ and finding words in their lists and in the vocabulary. An organ or finding they do not know is not compared at all.
- Weakest on set 4: a normal organ contradicted by the impression (1 of 5 caught), mostly where the organ or the finding is outside the lists.
- The impression is found by the last word "impression" anywhere in the text, including inside a sentence of the findings. A following "is" or "are" is eaten even when it starts another word ("Impression Ischemic changes" loses its first two letters).
- A sentence with no organ word is read as being about the first organ of the sentence before it.
- Unpunctuated dictation is cut into statements by rule; a wrong cut can hide or invent a disagreement.
- Measurements are compared by value only, not by what was measured. Any number in the impression that matches any number of the same kind in the findings passes.
- Only "ileum"/"ilium" is checked as a look-alike pair.
- The result holds flags only. The prototype also returned which checks ran, the highlighted critical words and the records it read; those are not ported. The dictation formatter in the prototype is not part of this package either.
- English only.

Differences from the Python that remain, none of which showed up on the test sets or in 16,000 generated comparison texts:

- Numbers written with non-Latin digits are read by Python and not by Dart.
- Rounding of a measurement to three decimals can differ in the last place for a value exactly half way (for example 0.0625 cm).
- Python lower-cases a Greek capital sigma at the end of a word differently.
- Characters outside the Basic Multilingual Plane (emoji) count as two positions in Dart and one in Python, which can shift the 45, 60 and 90 character windows the rules use.
