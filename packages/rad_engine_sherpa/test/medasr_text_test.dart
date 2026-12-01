import 'package:flutter_test/flutter_test.dart';
import 'package:rad_engine_sherpa/rad_engine_sherpa.dart';

void main() {
  test('section and noise tags are removed', () {
    expect(cleanMedAsrText('[FINDINGS] The liver is normal. [unintelligible] No lesion.'), 'The liver is normal. No lesion.');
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
