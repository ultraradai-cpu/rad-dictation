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
import 'corrections.dart';
import 'formatter.dart';
import 'macros.dart';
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

  /// The macro this sentence was replaced by, if it was a "macro ..." command.
  String? get macro => _macro;
  String? _macro;

  /// Remembered corrections that were applied to this sentence.
  List<Correction> get autoCorrected => _autoCorrected;
  List<Correction> _autoCorrected = const [];

  // True when the sentence was spoken at the cursor or over a selection.
  bool _inline = false;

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
  DictationSession({required this.report, required TwoPassController controller, this.target = Section.findings, this.corrections, this.macros})
      : _controller = controller;

  /// The radiologist's macros. A sentence that is only "macro" followed by the name is
  /// replaced by that macro's text.
  final Macros? macros;

  /// Expands a "macro ..." sentence. Returns the text to write and, when the
  /// sentence asked for a macro that could not be inserted safely, a flag.
  (String, Source, MergeDecision?) _expand(SessionSentence s, String text, Source normal) {
    final m = macros?.match(text);
    if (m == null) return (text, normal, null);
    if (m.macro != null) {
      s._macro = m.macro!.name;
      return (m.macro!.text, Source.macro, null);
    }
    s._macro = null;
    return (text, normal, MergeDecision(heard: '', rechecked: text, chosen: Chosen.rechecked, importance: Importance.review, reason: m.problem!));
  }

  /// Corrections the user asked the app to remember. Applied to every
  /// dictated sentence before it is written.
  final Corrections? corrections;

  String _corrected(SessionSentence s, String text) {
    final c = corrections;
    if (c == null) return text;
    final r = c.apply(text);
    s._autoCorrected = r.used;
    return r.text;
  }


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
        _liveText = formatDictation(u.text).text;
      case SentenceHeard():
        _liveText = '';
        if (report.isSigned) break;
        final s = _sentence(u.sentence);
        if (s._userEdited || s._rechecked) break;
        final (heardText, heardSource, heardProblem) = _expand(s, _corrected(s, formatDictation(u.text).text), Source.voice);
        if (heardProblem != null) s._flags = [heardProblem];
        _write(s, heardText, heardSource);
      case SentenceRechecked():
        final s = _sentence(u.sentence);
        final (better, betterSource, macroProblem) = _expand(s, _corrected(s, formatDictation(u.text).text), Source.correction);
        s._rechecked = true;
        s._flags = s._macro != null
            ? const [] // a macro's text is the user's own; the engines' wording of its name does not matter
            : macroProblem != null
                ? [macroProblem]
                : u.merged?.flags ??
                    [
                      for (final d in u.differences)
                        MergeDecision(heard: d.live, rechecked: d.recheck, chosen: Chosen.rechecked, importance: Importance.review, reason: 'the engines differ'),
                    ];
        if (report.isSigned) break;
        if (!u.applied || s._userEdited || s._offset == null && s._text.isNotEmpty) {
          if (better != s._text) s._suggestion = better;
        } else if (u.likelyAside && s._macro == null) {
          _write(s, '', Source.system);
          s._text = better;
          s._aside = true;
        } else {
          _write(s, better, betterSource);
        }
      case EngineFailed():
        failures.add(u);
    }
    onChange?.call();
  }

  SessionSentence _sentence(int controllerNumber) => _sentences.putIfAbsent(
      controllerNumber + _base, () => SessionSentence._(controllerNumber + _base, target, _controller, controllerNumber));

  ({Section section, int offset, int length})? _insertion;

  /// Where the next dictated sentence goes: it replaces [length] characters
  /// at [offset] in [section] (length 0 = insert at the cursor). Sentences
  /// after it follow on from there. Also makes [section] the target.
  void dictateAt(Section section, int offset, int length) {
    final size = report.text(section).length;
    final at = offset.clamp(0, size), len = length.clamp(0, size - at);
    _insertion = (section: section, offset: at, length: len);
    target = section;
  }

  /// Back to the default: new sentences go to the end of [target].
  void dictateAtEnd() => _insertion = null;

  /// The text that a dictated sentence replaced when it was spoken over a
  /// selection, with the sentence, newest last. The app uses this to offer
  /// "always correct X to Y".
  final List<({String replaced, SessionSentence sentence})> spokenOver = [];

  /// A change typed by the user. Use this instead of [Report.edit] so the
  /// session knows which sentences were touched.
  void userEdit(Section section, int offset, int deleteCount, String insert) {
    report.edit(section, offset, deleteCount, insert, source: Source.keyboard);
    final end = offset + deleteCount, delta = insert.length - deleteCount;
    final ins = _insertion;
    if (ins != null && ins.section == section) {
      if (end <= ins.offset) {
        _insertion = (section: section, offset: ins.offset + delta, length: ins.length);
      } else if (offset < ins.offset + ins.length || offset == ins.offset) {
        _insertion = (section: section, offset: offset + insert.length, length: 0);
      }
    }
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
    var current = report.text(s.section);
    final fresh = s._offset == null && s._text.isEmpty && s._length == 0;
    final ins = _insertion;
    final placed = fresh && ins != null && ins.section == s.section && ins.offset + ins.length <= current.length;
    if (fresh) {
      s._offset = placed ? ins.offset : current.length;
      if (placed) {
        // Spoken at the cursor or over a selection. Sentences the selection
        // cuts into are the user's from now on.
        s._length = ins.length;
        s._inline = true;
        final from = ins.offset, to = ins.offset + ins.length;
        for (final other in _sentences.values) {
          final o = other._offset;
          if (other == s || other.section != s.section || o == null) continue;
          if (from < o + other._length && to > o || (ins.length == 0 && from > o && from < o + other._length)) {
            other._offset = null;
            other._userEdited = true;
            other._markEdited();
          }
        }
        if (ins.length > 0) spokenOver.add((replaced: current.substring(from, to), sentence: s));
      }
    }
    final at = s._offset;
    if (at == null) return;
    final before = at == 0 ? '' : current[at - 1];
    final afterAt = at + s._length;
    final after = afterAt < current.length ? current[afterAt] : '';
    var body = text;
    if (s._inline && body.isNotEmpty) body = fitInline(body, before: current.substring(0, at), after: current.substring(afterAt));
    final joiner = body.isEmpty || at == 0 || before == '\n' || before == ' ' ? '' : ' ';
    final tail = s._inline && body.isNotEmpty && after.isNotEmpty && RegExp(r'[A-Za-z0-9(]').hasMatch(after) ? ' ' : '';
    final insert = '$joiner$body$tail';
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
    if (placed) {
      _insertion = (section: s.section, offset: at + insert.length, length: 0);
    } else if (_insertion != null && _insertion!.section == s.section && _insertion!.offset > at) {
      _insertion = (section: s.section, offset: _insertion!.offset + delta, length: _insertion!.length);
    } else if (_insertion != null && _insertion!.section == s.section && _insertion!.offset == at + s._length && s._inline) {
      _insertion = (section: s.section, offset: at + insert.length, length: 0);
    }
    s._length = insert.length;
    s._text = text;
  }
}

/// Makes dictated [text] fit in the middle of a sentence. Speech engines
/// write every piece as a sentence of its own ("Endplate."); when it lands
/// between other words it loses the capital and the full stop.
String fitInline(String text, {required String before, required String after}) {
  var out = text.trim();
  final prev = before.trimRight();
  final midSentence = prev.isNotEmpty && !RegExp(r'[.:!?\n]$').hasMatch(prev);
  if (midSentence && out.length > 1 && RegExp(r'^[A-Z][a-z]').hasMatch(out)) {
    out = out[0].toLowerCase() + out.substring(1);
  }
  final next = after.trimLeft();
  if (next.isNotEmpty && RegExp(r'^[a-z0-9,;(]').hasMatch(next) && out.endsWith('.')) {
    out = out.substring(0, out.length - 1);
  }
  return out;
}
