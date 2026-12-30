/// MedASR writes tags into its text: section names it heard, such as
/// `[FINDINGS]` or `[IMPRESSION]`, noise marks such as `[unintelligible]`, and
/// sometimes a tag cut off at either end (`IMPRESSION]`, `[IMPRE`). A section
/// name the radiologist said is kept as the word ("Impression"); everything
/// else in brackets is removed, and the spaces are tidied.
///
/// Dictation commands in braces (`{full stop}`, `{comma}`) are left for the
/// formatter in rad_core.
String cleanMedAsrText(String text) => text
    .replaceAllMapped(RegExp(r'\[?\b([A-Z][A-Z ]{2,30}[A-Z])\](?=\s|$|[{.,:;])|\[([A-Z][A-Z ]{2,30}[A-Z])\]?'), (m) {
      final tag = (m[1] ?? m[2])!.trim().toLowerCase();
      return _sections.contains(tag) ? ' ${tag[0].toUpperCase()}${tag.substring(1)} ' : ' ';
    })
    .replaceAll(RegExp(r'\[[^\]\s]*(?:\s[^\]\s]*){0,2}\]'), ' ')
    .replaceAll(RegExp(r'\[\w*'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

const _sections = {
  'findings', 'impression', 'technique', 'history', 'clinical history', 'indication', 'comparison', 'conclusion',
  'opinion', 'recommendation', 'recommendations', 'advice',
};
