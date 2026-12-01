/// Joins dictation to the report.
///
/// The controller says what was heard and re-checked; the session writes it
/// into the report, keeps track of where each sentence sits, and remembers
/// which sentences still need the radiologist's eye.
///
/// Rules the session keeps:
/// - Draft text for the sentence being spoken is shown but not written into
///   the report. The report gets the sentence at the first pause.
/// - A sentence the user has typed into is never changed by a later re-check.
///   The re-check is kept as a suggestion instead.
/// - A likely side remark is taken out of the report and kept in a list, from
///   which it can be put back. Nothing the engines heard is thrown away.
/// - Nothing is written into a signed report.
library;

import 'audio.dart';
import 'formatter.dart';
import 'merge.dart';
import 'report.dart';
import 'two_pass.dart';

/// One dictated sentence and where it stands.
class SessionSentence {
  SessionSentence._(this.number, this.section, this._controller, this._controllerNumber);

  /// The sentence's number in this session, counting from 1.
  final int number;

  // The controller that produced it, and the number it has there.
  final TwoPassController _controller;
  final int _controllerNumber;
  void _markEdited() => _controller.markEdited(_controllerNumber);
  final Section section;

  /// Where the sentence sits in its section. Null once the session can no
  /// longer vouch for the position (after an undo, or an edit across it).
  int? get offset => _offset;
  int? _offset;

  /// Length in the section, including the space that joins it to the text before.
  int get length => _length;
  int _length = 0;

  /// The sentence as last written by the engines.
  String get text => _text;
  String _text = '';

  bool get rechecked => _rechecked;
  bool _rechecked = false;

  /// True once the user has typed into this sentence.
  bool get userEdited => _userEdited;
  bool _userEdited = false;

  /// True while the sentence is held out of the report as a side remark.
  bool get aside => _aside;
  bool _aside = false;

  /// Differences between the engines that the radiologist should look at.
  List<MergeDecision> get flags => _flags;
  List<MergeDecision> _flags = const [];

  /// The re-checked text, when it was not applied because the user had
  /// already edited the sentence.
  String? get suggestion => _suggestion;
  String? _suggestion;

  /// True once the radiologist has dealt with the flags.
  bool get reviewed => _reviewed;
  bool _reviewed = false;

  bool get needsReview => !_reviewed && !_aside && (_flags.isNotEmpty || _suggestion != null);
  bool get hasCritical => _flags.any((f) => f.importance == Importance.critical);
}

class DictationSession {
  DictationSession({required this.report, required TwoPassController controller, this.target = Section.findings})
      : _controller = controller;

  final Report report;

  /// The controller of the current recording.
  TwoPassController get controller => _controller;
  TwoPassController _controller;
  var _base = 0;

  /// Starts a new recording in the same report with a fresh [controller].
  /// Sentence numbers carry on from the last recording. The engines can be
  /// the same ones; the controller must be new.
  void startRecording(TwoPassController controller) {
    _controller = controller;
    _base = _sentences.keys.fold(0, (a, b) => a > b ? a : b);
    _liveText = '';
  }

  /// The section new sentences go into. A sentence stays in the section it
  /// started in.
  Section target;

  /// Called after anything changes, so the screen can redraw.
  void Function()? onChange;

  /// Draft of the sentence being spoken. Not part of the report.
  String get liveText => _liveText;
  String _liveText = '';

  final Map<int, SessionSentence> _sentences = {};

  /// All sentences of this session, in order.
  List<SessionSentence> get sentences => _sentences.values.toList()..sort((a, b) => a.number.compareTo(b.number));

  /// Sentences that still need a look, most serious first.
  List<SessionSentence> get toReview => [
        for (final s in sentences)
          if (s.needsReview && s.hasCritical) s,
        for (final s in sentences)
          if (s.needsReview && !s.hasCritical) s,
      ];

  /// Side remarks held out of the report.
  List<SessionSentence> get asides => [
        for (final s in sentences)
          if (s.aside) s
      ];

  /// Engine failures, newest last. The text already shown stood in each case.
  final List<EngineFailed> failures = [];

  /// Runs dictation over [source] until it ends and the last sentence has
  /// been re-checked.
  Future<void> run(AudioSource source) async {
    final from = _controller;
    await for (final u in from.run(source)) {
      if (identical(from, _controller)) handle(u);
    }
    _liveText = '';
    onChange?.call();
  }

  /// Applies one update from the controller.
  void handle(DictationUpdate u) {
    switch (u) {
      case LiveText():
        _liveText = u.text;
      case SentenceHeard():
        _liveText = '';
        if (report.isSigned) break;
        final s = _sentence(u.sentence);
        if (s._userEdited || s._rechecked) break;
        _write(s, formatDictation(u.text).text, Source.voice);
      case SentenceRechecked():
        final s = _sentence(u.sentence);
        final better = formatDictation(u.text).text;
        s._rechecked = true;
        s._flags = u.merged?.flags ??
            [
              for (final d in u.differences)
                MergeDecision(heard: d.live, rechecked: d.recheck, chosen: Chosen.rechecked, importance: Importance.review, reason: 'the engines differ'),
            ];
        if (report.isSigned) break;
        if (!u.applied || s._userEdited || s._offset == null && s._text.isNotEmpty) {
          if (better != s._text) s._suggestion = better;
        } else if (u.likelyAside) {
          _write(s, '', Source.system);
          s._text = better;
          s._aside = true;
        } else {
          _write(s, better, Source.correction);
        }
      case EngineFailed():
        failures.add(u);
    }
    onChange?.call();
  }

  SessionSentence _sentence(int controllerNumber) => _sentences.putIfAbsent(
      controllerNumber + _base, () => SessionSentence._(controllerNumber + _base, target, _controller, controllerNumber));

  /// A change typed by the user. Use this instead of [Report.edit] so the
  /// session knows which sentences were touched.
  void userEdit(Section section, int offset, int deleteCount, String insert) {
    report.edit(section, offset, deleteCount, insert, source: Source.keyboard);
    final end = offset + deleteCount, delta = insert.length - deleteCount;
    for (final s in _sentences.values) {
      final at = s._offset;
      if (s.section != section || at == null) continue;
      final sEnd = at + s._length;
      if (end <= at && !(deleteCount == 0 && offset == at && s._length == 0)) {
        s._offset = at + delta; // the change is wholly before this sentence
      } else if (offset >= sEnd) {
        // wholly after: nothing to do
      } else {
        // The change touches the sentence: it is the user's now.
        s._offset = null;
        s._userEdited = true;
        s._markEdited();
      }
    }
    onChange?.call();
  }

  void undo() => _history(report.undo);
  void redo() => _history(report.redo);

  // After an undo or redo the session can no longer say where sentences sit,
  // so it stops changing them. New dictation still goes to the end.
  void _history(void Function() act) {
    act();
    for (final s in _sentences.values) {
      s._offset = null;
      if (!s._rechecked) {
        s._userEdited = true;
        s._markEdited();
      }
    }
    onChange?.call();
  }

  /// Puts a side remark back into the report where it was said.
  void restoreAside(int sentence) {
    final s = _sentences[sentence];
    if (s == null || !s._aside || report.isSigned) return;
    s._aside = false;
    final text = s._text;
    s._text = '';
    if (s._offset == null) {
      s._offset = report.text(s.section).length;
      s._length = 0;
    }
    _write(s, text, Source.system);
    onChange?.call();
  }

  /// The radiologist has looked at this sentence's flags.
  void markReviewed(int sentence) {
    final s = _sentences[sentence];
    if (s == null) return;
    s._reviewed = true;
    onChange?.call();
  }

  void _write(SessionSentence s, String text, Source source) {
    final current = report.text(s.section);
    if (s._offset == null && s._text.isEmpty && s._length == 0) s._offset = current.length;
    final at = s._offset;
    if (at == null) return;
    final before = at == 0 ? '' : current[at - 1];
    final joiner = text.isEmpty || at == 0 || before == '\n' || before == ' ' ? '' : ' ';
    final insert = '$joiner$text';
    if (insert == current.substring(at, at + s._length)) {
      s._text = text;
      return;
    }
    report.edit(s.section, at, s._length, insert, source: source);
    final delta = insert.length - s._length;
    for (final other in _sentences.values) {
      final o = other._offset;
      if (other != s && other.section == s.section && o != null && (o > at || o == at && other.number > s.number)) {
        other._offset = o + delta;
      }
    }
    s._length = insert.length;
    s._text = text;
  }
}
