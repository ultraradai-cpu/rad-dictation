// Development only. Scores the merge against sentences whose true text is known.
//
//   dart run bin/merge_eval.dart <pairs.json> --medical=<file> --english=<file> --phrases=<file>
//
// pairs.json is a list of {"heard": ..., "rechecked": ..., "ref": ...}. For every
// difference between the engines it reports whether the merge flagged it and
// whether the wording it kept is in the true text.
import 'dart:convert';
import 'dart:io';

import 'package:rad_core/rad_core.dart';

String norm(String s) => ' ${s.toLowerCase().replaceAll(RegExp(r"[^a-z0-9. ]"), ' ').replaceAll(RegExp(r'\s+'), ' ').trim()} ';

void main(List<String> args) {
  String opt(String name) => args.firstWhere((a) => a.startsWith('--$name=')).substring(name.length + 3);
  Set<String> words(String f) => File(f).readAsLinesSync().map((l) => l.trim().toLowerCase()).where((l) => l.isNotEmpty).toSet();
  final lexicon = SetLexicon(medical: words(opt('medical')), ordinary: words(opt('english')), phrases: words(opt('phrases')));
  final pairs = (jsonDecode(File(args[0]).readAsStringSync()) as List).cast<Map<String, Object?>>();
  final count = <String, int>{};
  void add(String k) => count[k] = (count[k] ?? 0) + 1;
  var flaggedSentences = 0;
  final verbose = args.contains('-v');
  for (final p in pairs) {
    final ref = norm(p['ref']! as String);
    final m = mergeTranscripts(p['heard']! as String, p['rechecked']! as String, lexicon);
    if (m.needsReview) flaggedSentences++;
    for (final d in m.decisions) {
      final kept = d.chosen == Chosen.heard ? d.heard : d.rechecked, other = d.chosen == Chosen.heard ? d.rechecked : d.heard;
      final right = ref.contains(norm(kept)), otherRight = ref.contains(norm(other));
      final level = d.importance == Importance.none ? 'silent' : 'flagged';
      add('$level, kept wording ${right ? 'right' : otherRight ? 'WRONG (other engine was right)' : 'wrong (so was the other)'}');
      if (verbose && level == 'silent' && !right) stdout.writeln('  silent: "${d.heard}" | "${d.rechecked}" kept ${d.chosen.name}: ${d.reason}');
    }
  }
  stdout.writeln('Sentences: ${pairs.length}, flagged for review: $flaggedSentences');
  for (final k in count.keys.toList()..sort()) {
    stdout.writeln('  $k: ${count[k]}');
  }
}
