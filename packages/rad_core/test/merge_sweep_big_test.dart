// Large safety sweep: 1,200 generated radiology sentences (26 report patterns, four accents,
// clean / room noise / faster speech; synthetic voices). Every key side, number, unit,
// negation and look-alike word is changed in the true text, and the change is merged in
// both directions with the engines' real output for that audio:
//  A. the changed text is MedASR's (the final text), the second opinion is Parakeet's real text;
//  B. MedASR's real text is final, the second opinion is the changed text.
// Every change must be flagged: critical in A, at least for review in B.
import 'dart:convert';
import 'dart:io';

import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

void main() {
  const lexDir = '../../apps/rad_dictation/assets/lexicon';
  Set<String> words(String f) =>
      File('$lexDir/$f').readAsLinesSync().map((l) => l.trim().toLowerCase()).where((l) => l.isNotEmpty).toSet();
  final lex = SetLexicon(medical: {...words('medical.txt'), ...words('medical_extra.txt')}, ordinary: words('english.txt'), phrases: words('phrases.txt'));
  Map<String, String> read(String f) => {
        for (final l in File(f).readAsLinesSync()) l.split('\t')[0]: l.contains('\t') ? l.split('\t')[1] : '',
      };
  final par = read('test/fixtures/big_parakeet.tsv'), med = read('test/fixtures/big_medasr.tsv');
  final sentences = (jsonDecode(File('test/fixtures/big_sentences.json').readAsStringSync()) as List).cast<Map<String, Object?>>();
  const swap = {
    'left': 'right', 'right': 'left', 'bilateral': 'left', 'hyperechoic': 'hypoechoic', 'hypoechoic': 'hyperechoic', 'isoechoic': 'hypoechoic',
    'anechoic': 'hypoechoic', 'hyperintense': 'hypointense', 'hypointense': 'hyperintense', 'ileum': 'ilium', 'medial': 'lateral',
    'lateral': 'medial', 'anterior': 'posterior', 'posterior': 'anterior', 'proximal': 'distal', 'distal': 'proximal', 'mid': 'distal',
    'hepatopetal': 'hepatofugal', 'hepatofugal': 'hepatopetal', 'direct': 'indirect', 'indirect': 'direct', 'mm': 'cm', 'cm': 'mm',
    'cc': 'ml', 'without': 'with', 'third': 'fourth', 'fourth': 'fifth', 'fifth': 'sixth', 'sixth': 'seventh', 'seventh': 'eighth',
    'eighth': 'ninth', 'ninth': 'tenth', 'tenth': 'ninth',
  };
  List<(String, String)> changes(String ref, List<Map<String, Object?>> keys) {
    final out = <(String, String)>[];
    final toks = ref.split(' ');
    for (final k in keys) {
      final key = k['k']! as String, cat = k['cat']! as String;
      if (cat == 'medical') continue;
      for (var i = 0; i < toks.length; i++) {
        final bare = toks[i].replaceAll(RegExp(r'[,.]$'), ''), tail = toks[i].substring(bare.length), lower = bare.toLowerCase();
        var reps = <String>[];
        if (cat == 'number' && RegExp(r'^\d+(\.\d+)?$').hasMatch(bare) && bare == key) {
          final n = double.parse(bare);
          reps = [
            bare.contains('.') ? (n + 1).toStringAsFixed(1) : '${n.toInt() + 1}',
            if (bare.contains('.')) bare.replaceAll('.', '') else if (bare.length >= 2) '${bare[0]}.${bare.substring(1)}',
            if (!bare.contains('.') && bare.length == 2) '${bare[0]} ${bare[1]}',
          ];
        } else if (cat == 'number' && RegExp(r'^[CL]\d+(-[CL]\d+)?$').hasMatch(bare) && lower.startsWith(key)) {
          reps = [bare.replaceFirstMapped(RegExp(r'^([CL])(\d+)'), (m) => '${m[1]}${int.parse(m[2]!) + 1}')];
        } else if (cat == 'negation' && lower == key) {
          reps = [key == 'without' ? 'with' : ''];
        } else if (lower == key && swap[lower] != null) {
          reps = [swap[lower]!];
        }
        for (final r in reps) {
          out.add(('$cat ${toks[i]} -> $r', ([...toks]..[i] = r.isEmpty ? '' : '$r$tail').where((x) => x.isNotEmpty).join(' ')));
        }
      }
    }
    return out;
  }

  test('every meaning change in 1,200 sentences is flagged, in both directions', () {
    var total = 0;
    final missedA = <String>[], missedB = <String>[];
    for (final s in sentences) {
      final id = (s['id']! as int).toString().padLeft(4, '0');
      for (final (what, changed) in changes(s['ref']! as String, (s['keys']! as List).cast<Map<String, Object?>>())) {
        total++;
        if (!mergeTranscripts(par[id]!, changed, lex).hasCritical) missedA.add('$id $what');
        if (!mergeTranscripts(changed, med[id]!, lex).needsReview) missedB.add('$id $what');
      }
    }
    expect(total, greaterThan(5000));
    expect(missedA, isEmpty, reason: 'wrong final text not flagged critical');
    expect(missedB, isEmpty, reason: 'wrong second opinion not flagged');
  });
}
