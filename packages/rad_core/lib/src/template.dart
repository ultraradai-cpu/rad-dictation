/// Report templates: ready-made text for a kind of study, for example a
/// normal ultrasound of the abdomen, that the radiologist then changes by
/// voice or keyboard. A template is plain data the user can edit.
library;

import 'report.dart';

class ReportTemplate {
  ReportTemplate({required this.id, required this.name, required this.modality, required Map<Section, String> text})
      : text = Map.unmodifiable(text);

  factory ReportTemplate.fromJson(Map<String, Object?> j) {
    final sections = (j['sections'] as Map?)?.cast<String, Object?>() ?? const {};
    for (final k in sections.keys) {
      if (!Section.values.any((s) => s.name == k)) throw FormatException('Unknown section in template: $k');
    }
    final id = j['id'], name = j['name'];
    if (id is! String || name is! String || id.isEmpty || name.isEmpty) {
      throw const FormatException('A template needs an id and a name.');
    }
    return ReportTemplate(
      id: id,
      name: name,
      modality: j['modality'] as String? ?? '',
      text: {for (final e in sections.entries) Section.values.byName(e.key): e.value! as String},
    );
  }

  final String id;
  final String name;

  /// For grouping in the list: "USG", "CT", "MRI", "X-ray"...
  final String modality;
  final Map<Section, String> text;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'modality': modality,
        'sections': {for (final e in text.entries) e.key.name: e.value},
      };
}

/// Writes [template] into [report]. Text already in a section is kept and the
/// template text goes after it on a new line. The whole insertion is recorded
/// as coming from a template, and each section can be undone.
void applyTemplate(Report report, ReportTemplate template) {
  for (final section in Section.values) {
    final text = template.text[section];
    if (text == null || text.isEmpty) continue;
    final current = report.text(section);
    final joiner = current.isEmpty || current.endsWith('\n') ? '' : '\n';
    report.append(section, '$joiner$text', source: Source.template);
  }
}
