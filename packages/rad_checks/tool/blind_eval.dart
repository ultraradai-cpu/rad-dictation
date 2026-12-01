// Scores the checks on a set of reports with one seeded error each (or none).
// An error counts as caught when a medium or high flag's evidence contains
// the phrase the test writer marked as wrong. Prints the same summary as the
// Python prototype's blind_eval2.py so the two can be compared line by line.
//
// Usage: dart run tool/blind_eval.dart <reports.json> [<vocab.json>] [-v] [--dump]
//   -v      also list false alarms, extra flags and missed errors
//   --dump  print every flag of every report as json instead of the summary
import 'dart:convert';
import 'dart:io';

import 'package:rad_checks/rad_checks.dart';

final _spaces = RegExp(r'\s+');
final _other = RegExp(r'[^a-z0-9. ]');

String _norm(String t) =>
    t.toLowerCase().replaceAll('-', ' ').replaceAll(_spaces, ' ').replaceAll(_other, '').trim();

String _cut(String s, int n) => s.length > n ? s.substring(0, n) : s;

void main(List<String> args) {
  final paths = args.where((a) => !a.startsWith('-')).toList();
  if (paths.isEmpty || paths.length > 2) {
    stderr.writeln('usage: blind_eval.dart <reports.json> [<vocab.json>] [-v] [--dump]');
    exit(64);
  }
  final verbose = args.contains('-v');
  final reports = (jsonDecode(File(paths[0]).readAsStringSync()) as List<dynamic>).cast<Map<String, dynamic>>();
  final vocabulary = paths.length == 2
      ? CheckVocabulary.fromJson(jsonDecode(File(paths[1]).readAsStringSync()) as Map<String, dynamic>)
      : CheckVocabulary.empty();

  if (args.contains('--dump')) {
    print(const JsonEncoder.withIndent(' ').convert([
      for (final r in reports)
        {
          'id': r['id'],
          'flags': [
            for (final f in checkReport(r['text'] as String, sex: r['sex'] as String?, vocabulary: vocabulary))
              {'check': f.check, 'severity': f.severity.name, 'message': f.message, 'evidence': f.evidence},
          ],
        },
    ]));
    return;
  }

  final total = <String, int>{}, hit = <String, int>{}, style = <String, int>{};
  void add(Map<String, int> m, String k) => m[k] = (m[k] ?? 0) + 1;
  final missed = <Map<String, dynamic>>[];
  final falseAlarms = <(Map<String, dynamic>, List<CheckFlag>)>[];
  final extras = <(Map<String, dynamic>, List<CheckFlag>)>[];
  for (final r in reports) {
    final flags = checkReport(r['text'] as String, sex: r['sex'] as String?, vocabulary: vocabulary);
    final alarms = flags.where((f) => f.severity != Severity.note).toList();
    final type = r['error_type'] as String;
    if (type == 'none') {
      add(total, 'clean');
      if (alarms.isEmpty) {
        add(hit, 'clean');
      } else {
        falseAlarms.add((r, alarms));
      }
      continue;
    }
    add(total, type);
    add(style, '${r['style']} n');
    final key = _norm(r['error_text'] as String);
    final on = alarms.where((f) => f.evidence.any((e) => _norm(e).contains(key) || key.contains(_norm(e)))).toList();
    final off = alarms.where((f) => !on.contains(f)).toList();
    if (on.isNotEmpty) {
      add(hit, type);
      add(style, '${r['style']} hit');
    } else {
      missed.add(r);
    }
    if (off.isNotEmpty) extras.add((r, off));
  }

  const order = [
    'wrong_side', 'negation_flip', 'normal_vs_impression', 'unit_swap', 'value_changed', 'sex_mismatch', //
    'ileum_ilium',
  ];
  int sum(Map<String, int> m) => order.fold(0, (n, e) => n + (m[e] ?? 0));
  int s(String k) => style[k] ?? 0;
  print('CAUGHT: ${order.map((e) => '$e ${hit[e] ?? 0}/${total[e] ?? 0}').join('  ')}');
  print('ALL ${sum(hit)}/${sum(total)}   punctuated ${s('punctuated hit')}/${s('punctuated n')}'
      '   run_on ${s('run_on hit')}/${s('run_on n')}');
  print('CLEAN without alarm: ${hit['clean'] ?? 0}/${total['clean'] ?? 0}'
      '   error reports with an extra unrelated alarm: ${extras.length}');
  if (!verbose) return;
  for (final (r, alarms) in falseAlarms) {
    for (final f in alarms) {
      print('  FALSE ALARM clean #${r['id']} ${f.check}: ${f.message} || '
          '${f.evidence.map((e) => _cut(e, 120)).join(' || ')}');
    }
  }
  for (final (r, alarms) in extras) {
    for (final f in alarms) {
      print('  EXTRA on #${r['id']} (${r['error_type']}) ${f.check}: ${f.message} || '
          '${f.evidence.map((e) => _cut(e, 100)).join(' || ')}');
    }
  }
  for (final r in missed) {
    print("  MISSED #${r['id']} [${r['style']}] ${r['error_type']}: ${r['error_description']} ('${r['error_text']}')");
  }
}
