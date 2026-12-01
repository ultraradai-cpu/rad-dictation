/// What a check hands back: a flag with the sentences it compared.
library;

/// How much a flag matters. [note] is for the reader's attention only;
/// [medium] and [high] are the ones that should stop a report going out
/// unread.
enum Severity { note, medium, high }

/// One thing a check found. Checks only flag, they never edit the report.
class CheckFlag {
  const CheckFlag({required this.check, required this.severity, required this.message, required this.evidence});

  /// Which check raised it: `laterality`, `negation`, `normal_vs_impression`,
  /// `measurement`, `sex` or `lookalike`.
  final String check;

  final Severity severity;

  /// One sentence for the radiologist, saying what does not agree.
  final String message;

  /// The report sentences the check compared, findings first.
  final List<String> evidence;

  @override
  String toString() => '$check/${severity.name}: $message';
}
