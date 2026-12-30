import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

void main() {
  String fmt(String s) => formatDictation(s).text;

  group('measurements', () {
    test('"into" between numbers becomes x, and the unit is shortened', () {
      expect(fmt('largest measuring approach 3.5 into 1.5 centimeter'), 'Largest measuring approx. 3.5 x 1.5 cm');
    });
    test('"by" between numbers becomes x', () {
      expect(fmt('cyst of 10 by 8 millimeters'), 'Cyst of 10 x 8 mm');
    });
    test('three dimensions', () {
      expect(fmt('prostate 38 into 30 into 32 millimetre'), 'Prostate 38 x 30 x 32 mm');
    });
    test('numbers themselves are never changed', () {
      expect(fmt('spleen measures 12.6 centimeter'), 'Spleen measures 12.6 cm');
    });
    test('"into" that is not between numbers is left alone', () {
      expect(fmt('extends into the left ureter'), 'Extends into the left ureter');
    });
    test('"by" that is not between numbers is left alone', () {
      expect(fmt('compressed by the mass'), 'Compressed by the mass');
    });
  });

  group('vertebral levels', () {
    test('neighbouring levels are joined', () {
      expect(fmt('more pronounced at C4 C5, C5 C6 and C6 C7 levels'), contains('C4-C5, C5-C6 and C6-C7'));
    });
    test('levels that are not neighbours are left alone', () {
      expect(fmt('fusion of C4 C7 noted'), contains('C4 C7'));
    });
    test('different regions are left alone', () {
      expect(fmt('from T12 L1 downwards'), contains('T12 L1'));
    });
  });

  group('spoken punctuation', () {
    test('full stop and comma', () {
      expect(fmt('liver is normal full stop spleen comma pancreas are normal'), 'Liver is normal. Spleen, pancreas are normal');
    });
    test('new line', () {
      expect(fmt('findings {colon} new line liver is normal'), 'Findings:\nLiver is normal');
    });
  });

  group('self-corrections', () {
    test('are marked and nothing is removed', () {
      final out = fmt('lesions with central highly suspicious sorry sorry multiple hepatic lesions');
      expect(out, contains(selfCorrectionMarker));
      expect(out, contains('central highly suspicious'));
      expect(out, contains('multiple hepatic lesions'));
    });
  });

  group('reporting', () {
    test('every rule that fired is listed with a count', () {
      final r = formatDictation('3.5 into 1.5 centimeter and 10 by 8 millimeter');
      final byRule = {for (final c in r.changes) c.rule: c.count};
      expect(byRule["measurement 'into/by' to x"], 2);
      expect(byRule['unit to cm'], 1);
      expect(byRule['unit to mm'], 1);
    });
    test('text that needs nothing reports no changes', () {
      expect(formatDictation('Liver is normal.').changes, isEmpty);
    });
    test('negations and sides pass through untouched', () {
      expect(fmt('no evidence of left renal calculus'), 'No evidence of left renal calculus');
    });
  });

  group('dictation commands', () {
    test("MedASR's marked commands become marks", () {
      expect(fmt('The liver is normal in size {full stop} The spleen is normal {full stop}'), 'The liver is normal in size. The spleen is normal.');
      expect(fmt('Gallbladder is distended {comma} wall thickness is normal {comma} no calculus is seen {full stop}'),
          'Gallbladder is distended, wall thickness is normal, no calculus is seen.');
      expect(fmt('Is there any history of trauma {question mark}'), 'Is there any history of trauma?');
      expect(fmt('The kidneys are normal {semicolon} no hydronephrosis {full stop}'), 'The kidneys are normal; no hydronephrosis.');
      expect(fmt('Lesion in segment 7 {open bracket} likely hemangioma {close bracket} {full stop}'), 'Lesion in segment 7 (likely hemangioma).');
      expect(fmt('No free fluid {full stop} {next line} Impression {colon} normal study {full stop}'), 'No free fluid.\nImpression: normal study.');
      expect(fmt('Mild fatty liver {period} No focal lesion {period}'), 'Mild fatty liver. No focal lesion.');
    });
    test('"query" said before a finding becomes a question mark in front of it', () {
      expect(fmt('{query} Early cholecystitis {full stop}'), '? Early cholecystitis.');
    });
    test('plain words that are commands in speech', () {
      expect(fmt('The liver is normal in size, full stop, the spleen is normal, full stop.'), 'The liver is normal in size. The spleen is normal.');
      expect(fmt('Is there any history of trauma? Question mark.'), 'Is there any history of trauma?');
      expect(fmt('no free fluid full stop next line impression'), 'No free fluid.\nImpression');
    });
    test('"colon", "period" and "query" as words are left alone unless marked', () {
      expect(fmt('Mural thickening of the sigmoid colon measuring 8 mm.'), 'Mural thickening of the sigmoid colon measuring 8 mm.');
      expect(fmt('Last menstrual period was 6 weeks ago.'), 'Last menstrual period was 6 weeks ago.');
      expect(fmt('The ascending colon, transverse colon and descending colon are normal.'),
          'The ascending colon, transverse colon and descending colon are normal.');
    });
    test('a mark said where the engine had already put one is not doubled', () {
      expect(fmt('The liver is normal. {full stop}'), 'The liver is normal.');
      expect(fmt('Normal study, {comma} no lesion'), 'Normal study, no lesion');
    });
    test('an unknown command keeps its words', () => expect(fmt('normal {exclamation} study'), 'Normal exclamation study'));
    test('decimals and abbreviations keep their full stops', () {
      expect(fmt('measuring 1.5 x 2.3 cm, e.g. a cyst'), 'Measuring 1.5 x 2.3 cm, e.g. a cyst');
    });
  });
}
