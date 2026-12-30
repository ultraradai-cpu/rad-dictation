import 'package:flutter_test/flutter_test.dart';
import 'package:rad_engine_sherpa/rad_engine_sherpa.dart';

void main() {
  test('noise tags are removed; a section name that was said is kept as the word', () {
    expect(cleanMedAsrText('[FINDINGS] The liver is normal. [unintelligible] No lesion.'), 'Findings The liver is normal. No lesion.');
  });
  test('a section tag missing its opening bracket is kept as the word', () {
    expect(cleanMedAsrText('IMPRESSION] {colon} Features of acute appendicitis {full stop}'), 'Impression {colon} Features of acute appendicitis {full stop}');
  });
  test('an unknown capitalised tag is removed', () {
    expect(cleanMedAsrText('[NOISE] Liver normal.'), 'Liver normal.');
  });
  test('ordinary capitals such as levels and TIRADS are not touched', () {
    expect(cleanMedAsrText('TIRADS 3 at C4-C5, MRI shows'), 'TIRADS 3 at C4-C5, MRI shows');
  });
  test('a tag cut off at the end is removed', () {
    expect(cleanMedAsrText('No fracture. [IMPRE'), 'No fracture.');
  });
  test('ordinary text is left alone apart from spaces', () {
    expect(cleanMedAsrText('  C4-C5   disc  bulge '), 'C4-C5 disc bulge');
  });
  test('a missing model is reported before anything is loaded', () {
    const model = SherpaModel(SherpaModelKind.medAsrCtc, '/no/such/folder');
    expect(model.isInstalled, isFalse);
    expect(model.missingFiles, hasLength(2));
    expect(SherpaSpeechEngine.start(model), throwsA(isA<SherpaEngineError>()));
  });
}
