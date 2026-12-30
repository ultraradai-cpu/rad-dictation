/// The report and its edit history.
///
/// A report's text is never changed in place. Every change is a
/// [ReportEvent]; the current text is the result of replaying the events in
/// order. The event list is append-only: undo and redo are events too, so the
/// history shows what the user actually did.
library;

/// The sections of a report, in display order.
enum Section { clinicalDetails, technique, findings, impression }

/// Where a change came from. Recorded on every event.
enum Source { voice, keyboard, formatter, template, correction, system, macro }

sealed class ReportEvent {
  ReportEvent({required this.at, required this.source});

  /// When the event happened (UTC).
  final DateTime at;
  final Source source;

  Map<String, Object?> toJson();

  static ReportEvent fromJson(Map<String, Object?> j) {
    final at = DateTime.parse(j['at']! as String);
    final source = Source.values.byName(j['source']! as String);
    switch (j['type']) {
      case 'edit':
        return TextEdit(
          section: Section.values.byName(j['section']! as String),
          offset: j['offset']! as int,
          deleted: j['deleted']! as String,
          inserted: j['inserted']! as String,
          at: at,
          source: source,
        );
      case 'undo':
        return Undo(at: at, source: source);
      case 'redo':
        return Redo(at: at, source: source);
      case 'sign':
        return SignOff(signedBy: j['signedBy']! as String, at: at, source: source);
      case 'reopen':
        return Reopen(reason: j['reason']! as String, at: at, source: source);
      default:
        throw FormatException('Unknown report event type: ${j['type']}');
    }
  }

  Map<String, Object?> _base(String type) =>
      {'type': type, 'at': at.toUtc().toIso8601String(), 'source': source.name};
}

/// Replaces [deleted] with [inserted] at [offset] in [section].
///
/// The deleted text is stored so the edit can be undone and so the history
/// shows exactly what was removed.
class TextEdit extends ReportEvent {
  TextEdit({
    required this.section,
    required this.offset,
    required this.deleted,
    required this.inserted,
    required super.at,
    required super.source,
  });

  final Section section;
  final int offset;
  final String deleted;
  final String inserted;

  @override
  Map<String, Object?> toJson() => {
        ..._base('edit'),
        'section': section.name,
        'offset': offset,
        'deleted': deleted,
        'inserted': inserted,
      };
}

class Undo extends ReportEvent {
  Undo({required super.at, required super.source});
  @override
  Map<String, Object?> toJson() => _base('undo');
}

class Redo extends ReportEvent {
  Redo({required super.at, required super.source});
  @override
  Map<String, Object?> toJson() => _base('redo');
}

/// The radiologist signs the report. No edits are accepted afterwards.
class SignOff extends ReportEvent {
  SignOff({required this.signedBy, required super.at, required super.source});
  final String signedBy;
  @override
  Map<String, Object?> toJson() => {..._base('sign'), 'signedBy': signedBy};
}

/// A signed report is opened for editing again. The reason is recorded.
class Reopen extends ReportEvent {
  Reopen({required this.reason, required super.at, required super.source});
  final String reason;
  @override
  Map<String, Object?> toJson() => {..._base('reopen'), 'reason': reason};
}

/// Thrown when an event cannot be applied to the report as it stands.
class ReportError implements Exception {
  ReportError(this.message);
  final String message;
  @override
  String toString() => 'ReportError: $message';
}

/// A report: an id, its event history, and the text that history produces.
class Report {
  Report(this.id, {DateTime Function()? clock}) : _clock = clock ?? (() => DateTime.now().toUtc());

  /// Rebuilds a report from stored events. Throws [ReportError] if the events
  /// do not form a valid history.
  factory Report.replay(String id, Iterable<ReportEvent> events, {DateTime Function()? clock}) {
    final report = Report(id, clock: clock);
    for (final e in events) {
      report._apply(e);
      report._events.add(e);
    }
    return report;
  }

  final String id;
  final DateTime Function() _clock;
  final List<ReportEvent> _events = [];
  final Map<Section, String> _text = {for (final s in Section.values) s: ''};
  final List<TextEdit> _applied = [];
  final List<TextEdit> _undone = [];
  String? _signedBy;
  DateTime? _signedAt;

  /// Called with each new event after it has been applied. The store uses this
  /// to write the event to disk.
  void Function(ReportEvent event)? onEvent;

  List<ReportEvent> get events => List.unmodifiable(_events);
  String text(Section section) => _text[section]!;
  bool get isSigned => _signedBy != null;
  String? get signedBy => _signedBy;
  DateTime? get signedAt => _signedAt;
  bool get canUndo => !isSigned && _applied.isNotEmpty;
  bool get canRedo => !isSigned && _undone.isNotEmpty;

  /// Replaces [deleteCount] characters at [offset] in [section] with [insert].
  void edit(Section section, int offset, int deleteCount, String insert, {required Source source}) {
    final current = _text[section]!;
    if (offset < 0 || deleteCount < 0 || offset + deleteCount > current.length) {
      throw ReportError('Edit outside the text of ${section.name}: offset $offset, delete $deleteCount, length ${current.length}.');
    }
    if (deleteCount == 0 && insert.isEmpty) return;
    _record(TextEdit(
      section: section,
      offset: offset,
      deleted: current.substring(offset, offset + deleteCount),
      inserted: insert,
      at: _clock(),
      source: source,
    ));
  }

  /// Adds [insert] to the end of [section].
  void append(Section section, String insert, {required Source source}) =>
      edit(section, _text[section]!.length, 0, insert, source: source);

  void undo({Source source = Source.keyboard}) => _record(Undo(at: _clock(), source: source));
  void redo({Source source = Source.keyboard}) => _record(Redo(at: _clock(), source: source));

  void sign(String signedBy, {Source source = Source.keyboard}) =>
      _record(SignOff(signedBy: signedBy, at: _clock(), source: source));

  void reopen(String reason, {Source source = Source.keyboard}) =>
      _record(Reopen(reason: reason, at: _clock(), source: source));

  void _record(ReportEvent e) {
    _apply(e); // throws before anything is stored if the event is not valid
    _events.add(e);
    onEvent?.call(e);
  }

  void _apply(ReportEvent e) {
    switch (e) {
      case TextEdit():
        _requireUnsigned('edit');
        _replace(e.section, e.offset, e.deleted, e.inserted);
        _applied.add(e);
        _undone.clear();
      case Undo():
        _requireUnsigned('undo');
        if (_applied.isEmpty) throw ReportError('Nothing to undo.');
        final last = _applied.removeLast();
        _replace(last.section, last.offset, last.inserted, last.deleted);
        _undone.add(last);
      case Redo():
        _requireUnsigned('redo');
        if (_undone.isEmpty) throw ReportError('Nothing to redo.');
        final next = _undone.removeLast();
        _replace(next.section, next.offset, next.deleted, next.inserted);
        _applied.add(next);
      case SignOff():
        _requireUnsigned('sign');
        if (e.signedBy.trim().isEmpty) throw ReportError('A report must be signed by a named person.');
        _signedBy = e.signedBy;
        _signedAt = e.at;
      case Reopen():
        if (!isSigned) throw ReportError('Only a signed report can be reopened.');
        if (e.reason.trim().isEmpty) throw ReportError('Reopening a signed report needs a reason.');
        _signedBy = null;
        _signedAt = null;
    }
  }

  void _requireUnsigned(String action) {
    if (isSigned) throw ReportError('Cannot $action: the report is signed. Reopen it first.');
  }

  void _replace(Section section, int offset, String expected, String insert) {
    final current = _text[section]!;
    final end = offset + expected.length;
    if (offset < 0 || end > current.length || current.substring(offset, end) != expected) {
      throw ReportError('History does not match the text of ${section.name} at offset $offset.');
    }
    _text[section] = current.replaceRange(offset, end, insert);
  }
}
