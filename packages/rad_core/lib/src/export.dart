/// Turns a report into text for other programs: plain text for pasting into
/// a PACS/RIS box, RTF for Word, HTML for anything that takes it.
library;

import 'report.dart';

const defaultHeadings = {
  Section.clinicalDetails: 'Clinical details',
  Section.technique: 'Technique',
  Section.findings: 'Findings',
  Section.impression: 'Impression',
};

List<(String, String)> _parts(Report report, Map<Section, String> headings) => [
      for (final s in Section.values)
        if (report.text(s).trim().isNotEmpty) (headings[s] ?? defaultHeadings[s]!, report.text(s).trim()),
    ];

/// Headings in capitals, a blank line between sections. Empty sections are
/// left out. Line ends are CR LF, which Windows text boxes expect.
String exportPlainText(Report report, {String? title, Map<Section, String> headings = defaultHeadings}) {
  final out = <String>[
    if (title != null && title.trim().isNotEmpty) title.trim().toUpperCase(),
    for (final (h, t) in _parts(report, headings)) '${h.toUpperCase()}:\n$t',
    if (report.isSigned) 'Signed: ${report.signedBy}',
  ];
  return out.join('\n\n').replaceAll('\r\n', '\n').replaceAll('\n', '\r\n');
}

String _rtf(String text) {
  final b = StringBuffer();
  for (final r in text.runes) {
    if (r == 0x5c || r == 0x7b || r == 0x7d) {
      b.write('\\${String.fromCharCode(r)}');
    } else if (r == 0x0a) {
      b.write('\\line ');
    } else if (r == 0x0d) {
      // dropped; the line feed carries the break
    } else if (r < 0x80) {
      b.writeCharCode(r);
    } else {
      // RTF wants UTF-16 units as signed 16-bit numbers.
      for (final u in String.fromCharCode(r).codeUnits) {
        b.write('\\u${u > 32767 ? u - 65536 : u}?');
      }
    }
  }
  return b.toString();
}

/// A small RTF document: bold headings, body text. Opens in Word.
String exportRtf(Report report, {String? title, Map<Section, String> headings = defaultHeadings}) {
  final b = StringBuffer(r'{\rtf1\ansi\deff0{\fonttbl{\f0 Calibri;}}\f0\fs22 ');
  if (title != null && title.trim().isNotEmpty) b.write('{\\b\\fs26 ${_rtf(title.trim())}}\\par\\par ');
  for (final (h, t) in _parts(report, headings)) {
    b.write('{\\b ${_rtf(h)}:}\\par ${_rtf(t)}\\par\\par ');
  }
  if (report.isSigned) b.write('Signed: ${_rtf(report.signedBy!)}\\par ');
  b.write('}');
  return b.toString();
}

String _html(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll('\r', '')
    .replaceAll('\n', '<br>');

/// An HTML fragment: a heading and a paragraph per section.
String exportHtml(Report report, {String? title, Map<Section, String> headings = defaultHeadings}) {
  final b = StringBuffer();
  if (title != null && title.trim().isNotEmpty) b.write('<h2>${_html(title.trim())}</h2>');
  for (final (h, t) in _parts(report, headings)) {
    b.write('<p><b>${_html(h)}:</b><br>${_html(t)}</p>');
  }
  if (report.isSigned) b.write('<p>Signed: ${_html(report.signedBy!)}</p>');
  return b.toString();
}
