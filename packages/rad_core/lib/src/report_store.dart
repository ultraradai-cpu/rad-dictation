/// Saves reports to disk as they are edited, and rebuilds them after a crash.
///
/// Autosave is a journal: each event is appended to the report's file and
/// flushed to disk as it happens, so there is no "unsaved" state to lose. On
/// load, the journal is replayed. If the app died while writing the last line,
/// that half-written line is ignored and everything before it is kept.
///
/// Pass a [LineCipher] to encrypt the journals. Real patient data must only
/// be stored with one.
library;

import 'dart:convert';
import 'dart:io';

import 'journal.dart';
import 'report.dart';

/// What [ReportStore.load] found.
class LoadedReport {
  const LoadedReport(this.report, {required this.droppedTail});

  final Report report;

  /// True when the journal ended in a half-written line (the app stopped while
  /// saving). The line was ignored; nothing before it was lost.
  final bool droppedTail;
}

class ReportStore {
  ReportStore(this.directory, {this.cipher}) {
    directory.createSync(recursive: true);
  }

  final Directory directory;

  /// Encrypts every journal line when set.
  final LineCipher? cipher;
  static const _suffix = '.journal.jsonl';

  Journal _journal(String id) => Journal(_file(id), name: 'report:$id', cipher: cipher);

  File _file(String id) {
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'Report ids may contain only letters, digits, - and _.');
    }
    return File('${directory.path}${Platform.pathSeparator}$id$_suffix');
  }

  /// Creates a new, empty report that saves itself as it is edited.
  Report create(String id, {DateTime Function()? clock}) {
    final journal = _journal(id);
    if (journal.exists) throw StateError('A report with id "$id" already exists.');
    journal.create();
    return _attach(Report(id, clock: clock), journal);
  }

  bool exists(String id) => _file(id).existsSync();

  /// When the report's journal last changed and how long it is, so a caller
  /// can tell whether a summary it made earlier is still current.
  (DateTime, int) stamp(String id) {
    final st = _file(id).statSync();
    return (st.modified, st.size);
  }

  /// Removes a report and its whole history. The app allows this only for
  /// reports that were never signed; a signed report is a medical record.
  void delete(String id) {
    final file = _file(id);
    if (file.existsSync()) file.deleteSync();
  }

  /// Removes a report. Only for a report that holds nothing: the app removes
  /// reports that were opened and left empty. Throws if it holds anything.
  void deleteEmpty(String id) {
    final file = _file(id);
    if (!file.existsSync()) return;
    if (file.lengthSync() > 0) throw StateError('Report "$id" is not empty and is kept.');
    file.deleteSync();
  }

  /// Ids of all stored reports.
  List<String> list() => [
        for (final f in directory.listSync().whereType<File>())
          if (f.path.endsWith(_suffix))
            f.uri.pathSegments.last.substring(0, f.uri.pathSegments.last.length - _suffix.length),
      ]..sort();

  /// Rebuilds a report from its journal and keeps saving further edits.
  LoadedReport load(String id, {DateTime Function()? clock}) {
    final journal = _journal(id);
    if (!journal.exists) throw StateError('No report with id "$id".');
    // Only an unfinished final line is expected after a crash. Damage anywhere
    // else means the file was altered and must not be hidden.
    final contents = journal.read((line) {
      try {
        return ReportEvent.fromJson(jsonDecode(line) as Map<String, Object?>);
      } on FormatException {
        rethrow;
      } on Object catch (e) {
        throw FormatException('Not a report event: $e');
      }
    });
    final report = Report.replay(id, contents.records, clock: clock);
    return LoadedReport(_attach(report, journal), droppedTail: contents.droppedTail);
  }

  Report _attach(Report report, Journal journal) {
    report.onEvent = (e) => journal.append(jsonEncode(e.toJson()));
    return report;
  }
}
