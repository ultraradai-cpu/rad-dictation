import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

void main() {
  final template = ReportTemplate(id: 'usg-abdomen', name: 'USG abdomen, normal', modality: 'USG', text: {
    Section.technique: 'Real-time ultrasound of the abdomen.',
    Section.findings: 'Liver is normal in size.\nGall bladder is normal.',
    Section.impression: 'No significant abnormality.',
  });

  group('templates', () {
    test('survive being saved and loaded', () {
      final again = ReportTemplate.fromJson(template.toJson());
      expect(again.name, template.name);
      expect(again.text, template.text);
    });
    test('a template without a name or with an unknown section is refused', () {
      expect(() => ReportTemplate.fromJson({'id': 'x'}), throwsFormatException);
      expect(() => ReportTemplate.fromJson({'id': 'x', 'name': 'y', 'sections': {'conclusion': 'z'}}), throwsFormatException);
    });
    test('applying writes each section, recorded as coming from a template', () {
      final r = Report('r');
      applyTemplate(r, template);
      expect(r.text(Section.findings), 'Liver is normal in size.\nGall bladder is normal.');
      expect(r.text(Section.clinicalDetails), '');
      expect(r.events.every((e) => e.source == Source.template), isTrue);
    });
    test('text already there is kept and the template goes on a new line', () {
      final r = Report('r')..append(Section.findings, 'Dictated first.', source: Source.voice);
      applyTemplate(r, template);
      expect(r.text(Section.findings), 'Dictated first.\nLiver is normal in size.\nGall bladder is normal.');
      r.undo();
      r.undo();
      r.undo();
      expect(r.text(Section.findings), 'Dictated first.');
    });
  });

  group('export', () {
    Report sample() => Report('r')
      ..append(Section.findings, 'Liver 12 cm {normal}.\nSpleen normal.', source: Source.voice)
      ..append(Section.impression, 'Normal study <no change> & stable.', source: Source.voice);

    test('plain text has headings, skips empty sections and uses Windows line ends', () {
      final t = exportPlainText(sample(), title: 'USG abdomen');
      expect(t, 'USG ABDOMEN\r\n\r\nFINDINGS:\r\nLiver 12 cm {normal}.\r\nSpleen normal.\r\n\r\nIMPRESSION:\r\nNormal study <no change> & stable.');
    });
    test('the signature is included once signed', () {
      final r = sample()..sign('Dr Test');
      expect(exportPlainText(r), endsWith('Signed: Dr Test'));
    });
    test('RTF escapes braces and non-English letters', () {
      final r = Report('r')..append(Section.findings, 'a{b}c\\d é', source: Source.voice);
      final t = exportRtf(r);
      expect(t, startsWith(r'{\rtf1'));
      expect(t, contains(r'a\{b\}c\\d \u233?'));
      expect(t, endsWith('}'));
    });
    test('HTML escapes markup', () {
      final t = exportHtml(sample());
      expect(t, contains('&lt;no change&gt; &amp; stable'));
      expect(t, contains('Liver 12 cm {normal}.<br>Spleen normal.'));
    });
  });
}
