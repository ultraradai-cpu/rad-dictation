/// The wider vocabulary the checks fall back on for organs and findings the
/// hand-written lists do not know.
library;

import 'patterns.dart';

/// Organ and finding terms taken from RadLex, keyed by the lower-case term.
///
/// The data is not part of this package: RadLex must ship with its licence
/// text, which the app takes care of. The app loads the json and passes the
/// decoded map to [CheckVocabulary.fromJson]. Without it the checks still run
/// on their own lists; they just know fewer words.
class CheckVocabulary {
  CheckVocabulary._(this.anatomy, this.findings);

  /// No extra terms: the hand-written lists only.
  CheckVocabulary.empty() : this._(const {}, const {});

  /// Reads the decoded vocabulary json:
  ///
  /// ```json
  /// {"anatomy":  {"<term>": {"name": "<preferred name>"}},
  ///  "findings": {"<term>": {"name": "...", "kind": "clinical finding", "sites": ["<organ>"]}}}
  /// ```
  ///
  /// Where a preferred name is one the hand-written lists already know, the
  /// term is filed under that organ or finding, so "hepatic vein" and "liver"
  /// are compared as the same organ.
  factory CheckVocabulary.fromJson(Map<String, dynamic> json) {
    String? hand(List<(RegExp, String)> patterns, String name) {
      final got = handSpans(patterns, name);
      return got.isEmpty ? null : got.first.name;
    }

    final anatomy = <String, String>{};
    final rawAnatomy = json['anatomy'] as Map<String, dynamic>? ?? const {};
    for (final MapEntry(key: term, value: v as Map<String, dynamic>) in rawAnatomy.entries) {
      final name = v['name'] as String;
      anatomy[term] = hand(organPatterns, name) ?? name;
    }

    final findings = <String, ({String concept, String? site})>{};
    final rawFindings = json['findings'] as Map<String, dynamic>? ?? const {};
    for (final MapEntry(key: term, value: v as Map<String, dynamic>) in rawFindings.entries) {
      // RadLex "imaging observations" are neutral descriptors (enhancement,
      // signal), not abnormalities.
      if (v['kind'] != 'clinical finding') continue;
      final name = v['name'] as String;
      String? site;
      for (final s in (v['sites'] as List<dynamic>).cast<String>()) {
        if (!_vagueSites.contains(s)) {
          site = s;
          break;
        }
      }
      findings[term] = (
        concept: hand(conceptPatterns, name) ?? 'rl:$name',
        site: site == null || site.isEmpty ? null : hand(organPatterns, site) ?? site,
      );
    }
    return CheckVocabulary._(anatomy, findings);
  }

  static const _vagueSites = {'vein', 'artery', 'bone organ', 'organ'};

  /// Anatomy term -> the organ it is compared as.
  final Map<String, String> anatomy;

  /// Finding term -> the finding it is compared as, and the organ the term
  /// itself names, if any ("gallstone in bile duct").
  final Map<String, ({String concept, String? site})> findings;

  bool get isEmpty => anatomy.isEmpty && findings.isEmpty;
}
