import 'package:rad_checks/rad_checks.dart';
import 'package:test/test.dart';

// Four cases per check where they apply: a normal case, a false-alarm guard,
// a miss guard, and a case where the check has too little to go on.
// All text here is made up for the test.

List<CheckFlag> flags(String text, String check, {String? sex}) =>
    [for (final f in checkReport(text, sex: sex)) if (f.check == check) f];

List<CheckFlag> high(String text, String check, {String? sex}) =>
    [for (final f in flags(text, check, sex: sex)) if (f.severity == Severity.high) f];

void main() {
  group('laterality', () {
    test('the same side in findings and impression is not flagged', () {
      expect(
          flags('Right kidney shows a 5 mm calculus. Left kidney is normal. Impression: right renal calculus.',
              'laterality'),
          isEmpty);
    });
    test('a finding on both sides explains either side in the impression', () {
      expect(
          flags('Both kidneys show calculi. Impression: left renal calculus and right renal calculus.', 'laterality'),
          isEmpty);
    });
    test('the wrong side in the impression is flagged high, with both sentences', () {
      final f = flags('Right kidney shows a 5 mm calculus. Impression: left renal calculus.', 'laterality');
      expect(f, isNotEmpty);
      expect(f.first.severity, Severity.high);
      expect(f.first.evidence, ['Right kidney shows a 5 mm calculus', 'left renal calculus']);
    });
    test('without an impression the check does not run', () {
      expect(flags('Right kidney shows a 5 mm calculus.', 'laterality'), isEmpty);
    });
  });

  group('negation', () {
    test('a denial of something else is not flagged', () {
      expect(flags('No free fluid. Liver shows fatty changes. Impression: fatty liver.', 'negation'), isEmpty);
    });
    test('a denial in one organ does not contradict the finding in another', () {
      expect(
          flags('Liver: no focal lesion. Right kidney shows a cystic lesion. Impression: right renal cystic lesion.',
              'negation'),
          isEmpty);
    });
    test('findings deny it, impression states it', () {
      expect(
          flags('No evidence of free fluid in the peritoneal cavity. Impression: free fluid in the peritoneal cavity.',
              'negation'),
          isNotEmpty);
    });
    test('denied in both places is fine', () {
      expect(flags('No evidence of appendicitis. Impression: no evidence of appendicitis.', 'negation'), isEmpty);
    });
    test('"without" is a denial too', () {
      expect(flags('Gallbladder is distended without calculi. Impression: gallbladder calculi.', 'negation'),
          isNotEmpty);
    });
  });

  group('normal versus impression', () {
    test('an abnormal organ in both places is not flagged', () {
      expect(flags('Liver shows fatty changes. Both kidneys are normal. Impression: fatty liver.', 'normal_vs_impression'),
          isEmpty);
    });
    test('an impression that denies a finding in a normal organ is not flagged high', () {
      expect(high('Both kidneys are normal. Impression: no renal calculus.', 'normal_vs_impression'), isEmpty);
    });
    test('an organ in a list of normal organs, then abnormal in the impression, is flagged high', () {
      final f = flags(
          'Portal vein, gallbladder, pancreas, spleen, both kidneys are normal. '
          'Impression: bilateral medical renal disease grade 2.',
          'normal_vs_impression');
      expect(f, isNotEmpty);
      expect(f.first.severity, Severity.high);
    });
    test('an organ the findings never mention is a note only', () {
      final f = flags('Liver is normal. Impression: splenic cyst.', 'normal_vs_impression');
      expect(f, isNotEmpty);
      expect(f.first.severity, Severity.note);
    });
  });

  group('measurements', () {
    test('the same value is not flagged', () {
      expect(flags('Calculus measuring 8 mm in right ureter. Impression: 8 mm right ureteric calculus.', 'measurement'),
          isEmpty);
    });
    test('the same size written in the other unit is not flagged', () {
      expect(flags('Cyst measures 1.2 cm. Impression: 12 mm cyst.', 'measurement'), isEmpty);
    });
    test('a cm/mm mix-up is flagged high', () {
      final f = flags('Lesion measures 3.5 x 1.5 cm in segment 8. Impression: 3.5 mm lesion in segment 8.', 'measurement');
      expect(f, isNotEmpty);
      expect(f.first.severity, Severity.high);
    });
    test('a rounded value is a note only', () {
      final f = flags('Spleen measures 12.6 cm. Impression: splenomegaly, 13 cm.', 'measurement');
      expect(f, isNotEmpty);
      expect(f.first.severity, Severity.note);
    });
    test('a value far from every value in the findings is flagged medium', () {
      final f = flags('Spleen measures 12 cm. Impression: splenomegaly, 18 cm.', 'measurement');
      expect(f.single.severity, Severity.medium);
    });
    test('without an impression the check does not run', () {
      expect(flags('Spleen measures 12 cm.', 'measurement'), isEmpty);
    });
    test('a decimal point does not end a sentence', () {
      final f = flags('Cyst measures 3.5 cm. Impression: 35 cm cyst.', 'measurement');
      expect(f.single.evidence, ['Cyst measures 3.5 cm', '35 cm cyst']);
    });
  });

  group('patient sex', () {
    test('an organ of the right sex is not flagged', () {
      expect(flags('Uterus is anteverted. Impression: normal study.', 'sex', sex: 'female'), isEmpty);
    });
    test('an organ of the other sex is flagged', () {
      expect(high('Prostate is enlarged. Impression: prostatomegaly.', 'sex', sex: 'female'), isNotEmpty);
    });
    test('an organ of the other sex that is said to be absent is a note only', () {
      final f = flags('Uterus is not seen. Impression: normal study.', 'sex', sex: 'male');
      expect(f, isNotEmpty);
      expect(f.first.severity, Severity.note);
    });
    test('without the patient sex the check does not run', () {
      expect(flags('Uterus is anteverted. Impression: normal study.', 'sex'), isEmpty);
      expect(flags('Uterus is anteverted. Impression: normal study.', 'sex', sex: 'unknown'), isEmpty);
    });
  });

  group('look-alike words', () {
    test('ileum among bowel words is not flagged high', () {
      expect(high('Wall thickening of the terminal ileum.', 'lookalike'), isEmpty);
    });
    test('ilium among bowel words is flagged high', () {
      expect(high('Mural thickening involving the distal ilium, IC junction and cecum.', 'lookalike'), isNotEmpty);
    });
    test('ileum among bone words is flagged high', () {
      expect(high('Lytic lesion in the left ileum.', 'lookalike'), isNotEmpty);
    });
    test('with no context either way it is a note', () {
      final f = flags('The ilium appears normal.', 'lookalike');
      expect(f, isNotEmpty);
      expect(f.first.severity, Severity.note);
    });
    test('this check runs without an impression', () {
      expect(checkReport('Lytic lesion in the left ileum.').single.check, 'lookalike');
    });
  });

  group('result', () {
    test('the same text gives the same flags every time', () {
      const text = 'Right kidney shows a 5 mm calculus. Impression: left renal calculus measuring 5 cm.';
      String show(List<CheckFlag> flags) => flags.map((f) => '$f ${f.evidence}').join('\n');
      expect(show(checkReport(text)), show(checkReport(text)));
      expect(checkReport(text), isNotEmpty);
    });
    test('a consistent report has no flags', () {
      expect(checkReport('Liver is normal. Impression: normal study.', sex: 'male'), isEmpty);
    });
    test('empty text has no flags', () {
      expect(checkReport(''), isEmpty);
    });
    test('flags come in a fixed order of checks', () {
      final f = checkReport(
          'Right kidney shows a 5 mm calculus. No free fluid. Prostate is normal. '
          'Impression: left renal calculus of 9 mm. Free fluid. Lytic lesion in the ileum.',
          sex: 'female');
      final order = [for (final x in f) x.check];
      expect(order.toSet().toList(),
          ['laterality', 'negation', 'normal_vs_impression', 'measurement', 'sex', 'lookalike']);
    });
    test('severities sort from note to high', () {
      expect(Severity.note.index < Severity.medium.index, isTrue);
      expect(Severity.medium.index < Severity.high.index, isTrue);
    });
  });

  group('unpunctuated dictation', () {
    test('a run-on report is cut into statements before it is compared', () {
      const findings = 'liver is normal in size and echotexture gall bladder is well distended '
          'pancreas is normal spleen is normal in size right kidney shows a 6 mm calculus in the lower pole '
          'left kidney is normal urinary bladder is well distended there is no free fluid';
      final f = flags('$findings impression left renal calculus', 'laterality');
      expect(f.single.evidence, ['right kidney shows a 6 mm calculus in the lower pole', 'left renal calculus']);
    });
  });
}
