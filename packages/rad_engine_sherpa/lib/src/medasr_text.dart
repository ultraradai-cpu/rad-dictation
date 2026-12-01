/// MedASR writes tags into its text, such as `[FINDINGS]` or
/// `[unintelligible]`, and sometimes a tag that is cut off at the end of a
/// chunk. This removes them and tidies the spaces. The section tags could be
/// used later; for now they are dropped.
String cleanMedAsrText(String text) => text
    .replaceAll(RegExp(r'\[[^\]\s]*(?:\s[^\]\s]*){0,2}\]'), ' ')
    .replaceAll(RegExp(r'\[\w*'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
