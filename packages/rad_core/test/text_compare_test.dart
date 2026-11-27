import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

void main() {
  test('identical text has no differences, whatever the case or punctuation', () {
    expect(diffWords('Liver is normal.', 'liver is normal'), isEmpty);
  });
  test('a swapped word is reported with both versions', () {
    final d = diffWords('hypoechoic lesion in the left lobe', 'hyperechoic lesion in the left lobe');
    expect(d, hasLength(1));
    expect(d.single.live, 'hypoechoic');
    expect(d.single.recheck, 'hyperechoic');
  });
  test('a word only one engine heard is reported', () {
    final d = diffWords('no focal lesion', 'focal lesion');
    expect(d.single.live, 'no');
    expect(d.single.recheck, '');
  });
  test('separate differences stay separate', () {
    final d = diffWords('left kidney shows a calculus of 6 mm', 'right kidney shows a calculus of 8 mm');
    expect(d.map((x) => '${x.live}>${x.recheck}'), ['left>right', '6>8']);
  });
  test('decimal numbers are compared whole', () {
    expect(diffWords('measures 3.5 cm', 'measures 3.6 cm').single.live, '3.5');
  });
  test('hesitation sounds are not a disagreement', () {
    expect(diffWords('uh clinical correlation is advised', 'Clinical correlation is advised.'), isEmpty);
    expect(diffWords('um', 'uh'), isEmpty);
  });
  test('the unit mm is never treated as a hesitation sound', () {
    expect(diffWords('measures 8 mm', 'measures 8').single.live, 'mm');
  });
  test('noise and hesitation sounds are not spoken content', () {
    for (final t in ['', 'Um', 'Mm-hmm.', 'Oh', 'uh uh']) {
      expect(hasSpokenContent(t), isFalse, reason: t);
    }
    expect(hasSpokenContent('measures 8 mm'), isTrue);
    expect(hasSpokenContent('Hello.'), isTrue); // a real word: not for the controller to judge
  });
  test('critical words are listed in order', () {
    expect(criticalWordsIn('Hypoechoic lesion in the left lobe; right kidney normal.'), ['hypoechoic', 'left', 'right']);
    expect(criticalWordsIn('Liver is normal.'), isEmpty);
  });
}
