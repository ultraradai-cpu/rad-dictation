/// Saves reports to disk as they are edited, and rebuilds them after a crash.
///
/// Autosave is a journal: each event is appended to the report's file and
/// flushed to disk as it happens, so there is no "unsaved" state to lose. On
/// load, the journal is replayed. If the app died while writing the last line,
/// that half-written line is ignored and everything before it is kept.
///
/// Storage is plain text for now. Encryption at rest is required before real
/// patient data is stored, and is not implemented here.
library;

import 'dart:convert';
import 'dart:io';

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
  ReportStore(this.directory) {
    directory.createSync(recursive: true);
  }

  final Directory directory;
  static const _suffix = '.journal.jsonl';

  File _file(String id) {
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'Report ids may contain only letters, digits, - and _.');
    }
    return File('${directory.path}${Platform.pathSeparator}$id$_suffix');
  }

  /// Creates a new, empty report that saves itself as it is edited.
  Report create(String id, {DateTime Function()? clock}) {
    final file = _file(id);
    if (file.existsSync()) throw StateError('A report with id "$id" already exists.');
    file.writeAsStringSync('', flush: true);
    return _attach(Report(id, clock: clock), file);
  }

  bool exists(String id) => _file(id).existsSync();

  /// Ids of all stored reports.
  List<String> list() => [
        for (final f in directory.listSync().whereType<File>())
          if (f.path.endsWith(_suffix))
            f.uri.pathSegments.last.substring(0, f.uri.pathSegments.last.length - _suffix.length),
      ]..sort();

  /// Rebuilds a report from its journal and keeps saving further edits.
  LoadedReport load(String id, {DateTime Function()? clock}) {
    final file = _file(id);
    if (!file.existsSync()) throw StateError('No report with id "$id".');
    final raw = file.readAsStringSync();
    final lines = raw.split('\n');
    final complete = raw.endsWith('\n') || raw.isEmpty;
    final events = <ReportEvent>[];
    var dropped = false;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.isEmpty) continue;
      final isLast = i == lines.length - 1;
      try {
        events.add(ReportEvent.fromJson(jsonDecode(line) as Map<String, Object?>));
      } on FormatException {
        // Only an unfinished final line is expected after a crash. Damage
        // anywhere else means the file was altered and must not be hidden.
        if (isLast && !complete) {
          dropped = true;
        } else {
          rethrow;
        }
      }
    }
    if (dropped) {
      // Remove the broken tail so the next event starts on a clean line.
      final good = events.map((e) => '${jsonEncode(e.toJson())}\n').join();
      file.writeAsStringSync(good, flush: true);
    }
    final report = Report.replay(id, events, clock: clock);
    return LoadedReport(_attach(report, file), droppedTail: dropped);
  }

  Report _attach(Report report, File file) {
    report.onEvent = (e) => file.writeAsStringSync('${jsonEncode(e.toJson())}\n', mode: FileMode.append, flush: true);
    return report;
  }
}
