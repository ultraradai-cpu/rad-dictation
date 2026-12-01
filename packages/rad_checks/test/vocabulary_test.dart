import 'package:rad_checks/rad_checks.dart';
import 'package:test/test.dart';

// A few made-up entries in the shape of the vocabulary json. The real
// vocabulary is not in this package.
final vocabulary = CheckVocabulary.fromJson({
  'anatomy': {
    'thymus': {'name': 'thymus'},
    'thymic gland': {'name': 'thymus'},
    'suprarenal gland': {'name': 'adrenal gland'},
    'penis': {'name': 'penis'},
  },
  'findings': {
    'gallstone': {
      'name': 'gallstone',
      'kind': 'clinical finding',
      'sites': ['organ', 'gallbladder'],
    },
    'biliary sludge': {'name': 'biliary sludge', 'kind': 'clinical finding', 'sites': <String>[]},
    'renal stone': {
      'name': 'calculus',
      'kind': 'clinical finding',
      'sites': ['kidney'],
    },
    'ring enhancement': {
      'name': 'ring enhancement',
      'kind': 'imaging observation',
      'sites': ['brain'],
    },
  },
});

void main() {
  test('the empty vocabulary has no terms', () {
    expect(CheckVocabulary.empty().isEmpty, isTrue);
    expect(CheckVocabulary.fromJson({}).isEmpty, isTrue);
  });
  test('a term whose name the hand lists know is filed under that organ', () {
    expect(vocabulary.anatomy['suprarenal gland'], 'adrenal');
    expect(vocabulary.anatomy['thymic gland'], 'thymus');
  });
  test('a finding is filed under a known finding, or kept under its own name', () {
    expect(vocabulary.findings['renal stone'], (concept: 'calculus', site: 'kidney'));
    expect(vocabulary.findings['biliary sludge'], (concept: 'rl:biliary sludge', site: null));
  });
  test('vague sites are skipped for the first real organ', () {
    expect(vocabulary.findings['gallstone']!.site, 'gallbladder');
  });
  test('imaging observations are left out: they are descriptions, not abnormalities', () {
    expect(vocabulary.findings.containsKey('ring enhancement'), isFalse);
  });

  test('an organ only the vocabulary knows is seen in the impression', () {
    const text = 'Liver is normal. Impression: thymus cyst.';
    expect(checkReport(text), isEmpty);
    final f = checkReport(text, vocabulary: vocabulary);
    expect(f.single.check, 'normal_vs_impression');
    expect(f.single.severity, Severity.note);
    expect(f.single.message, contains('thymus'));
  });
  test('a finding only the vocabulary knows can be contradicted', () {
    const text = 'No gallstones. Impression: gallstones.';
    expect(checkReport(text), isEmpty);
    final f = checkReport(text, vocabulary: vocabulary);
    expect(f.single.check, 'negation');
    expect(f.single.evidence, ['No gallstones', 'gallstones']);
  });
  test('a plural matches the singular term', () {
    final f = checkReport('Liver is normal. Impression: suprarenal glands show a cyst.', vocabulary: vocabulary);
    expect(f.single.message, contains('adrenal'));
  });
  test('the patient-sex check knows the vocabulary names of organs', () {
    expect(checkReport('Penis is normal.', sex: 'female'), isEmpty);
    final f = checkReport('Penis is normal.', sex: 'female', vocabulary: vocabulary);
    expect(f.single.check, 'sex');
    expect(f.single.severity, Severity.high);
  });
}
