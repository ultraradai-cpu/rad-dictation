import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:rad_checks/rad_checks.dart';
import 'package:rad_core/rad_core.dart';

import 'brand.dart';
import 'home_page.dart' show ReportSummary;
import 'words_page.dart';
import 'mic_page.dart';
import 'mic_source.dart';
import 'services.dart';
import 'theme.dart';
import 'ui.dart';

const _sectionNames = {
  Section.clinicalDetails: 'Clinical details',
  Section.technique: 'Technique',
  Section.findings: 'Findings',
  Section.impression: 'Impression',
};

/// The text the report checks read: findings, then the impression under its heading.
String textForChecks(Report report) {
  final findings = report.text(Section.findings).trim(),
      impression = report.text(Section.impression).trim();
  return impression.isEmpty ? findings : '$findings\nImpression: $impression';
}

/// A stretch of a section's text to be marked.
class Mark {
  const Mark(this.start, this.end, this.kind);
  final int start, end;

  /// `critical`, `review` or `auto` (a remembered correction was applied).
  final String kind;
}

/// A text controller that paints [marks] behind the text.
class MarkedTextController extends TextEditingController {
  List<Mark> marks = const [];
  RadColors? colors;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final c = colors;
    final valid = [
      for (final m in marks)
        if (m.start >= 0 && m.end <= text.length && m.start < m.end) m,
    ]..sort((a, b) => a.start.compareTo(b.start));
    if (c == null || valid.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final spans = <TextSpan>[];
    var at = 0;
    for (final m in valid) {
      if (m.start < at) continue; // overlapping marks: the first one wins
      if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start)));
      spans.add(
        TextSpan(
          text: text.substring(m.start, m.end),
          style: switch (m.kind) {
            'critical' => TextStyle(
              backgroundColor: c.criticalFill,
              decoration: TextDecoration.underline,
              decorationColor: c.critical,
              decorationThickness: 2,
            ),
            'review' => TextStyle(
              backgroundColor: c.reviewFill,
              decoration: TextDecoration.underline,
              decorationColor: c.review,
              decorationThickness: 2,
            ),
            _ => TextStyle(
              decoration: TextDecoration.underline,
              decorationStyle: TextDecorationStyle.dotted,
              decorationColor: c.ok,
            ),
          },
        ),
      );
      at = m.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return TextSpan(style: style, children: spans);
  }
}

/// One report: dictate, type, review flags, check, sign and export.
class ReportPage extends StatefulWidget {
  const ReportPage({
    super.key,
    required this.services,
    required this.reportId,
    this.create = false,
    this.audioSource,
  });

  final AppServices services;
  final String reportId;
  final bool create;

  /// Replaces the microphone. For tests.
  final AudioSource Function()? audioSource;

  @override
  State<ReportPage> createState() => ReportPageState();
}

class ReportPageState extends State<ReportPage> {
  late final Report report;
  late final DictationSession session;
  final Map<Section, MarkedTextController> _text = {
    for (final s in Section.values) s: MarkedTextController(),
  };
  final Map<Section, FocusNode> _focus = {
    for (final s in Section.values) s: FocusNode(),
  };
  var _applying = false;
  String? _loadNote;
  var _deleted = false;

  MicSource? _mic;
  var _recording = false;
  var _finishing = false;
  var _loadingModels = false;
  String? _error;

  List<CheckFlag>? _checks;
  String? _sex;

  // Where the cursor last was, so dictation can go there.
  Section? _cursorSection;
  TextSelection? _cursor;

  // A burst of typing, watched to see whether the user replaced a word.
  Section? _burstSection;
  String? _burstBefore;
  Timer? _burstTimer;
  var _spokenOverSeen = 0;

  /// A correction the user just made, offered for remembering.
  ({String from, String to})? _offer;

  AppServices get s => widget.services;

  @override
  void initState() {
    super.initState();
    if (widget.create) {
      report = s.store.create(widget.reportId);
    } else {
      final loaded = s.store.load(widget.reportId);
      report = loaded.report;
      if (loaded.droppedTail) _loadNote = 'The app stopped while saving last time. The last half-saved change was dropped; everything before it is here.';
    }
    // The controller is replaced at each recording; this one is never run.
    session = DictationSession(
      report: report,
      controller: _newController(_NoEngine(), _NoEngine()),
      corrections: s.corrections,
      macros: s.macros,
    )..onChange = _onSessionChange;
    for (final section in Section.values) {
      _text[section]!.addListener(() => _noteCursor(section));
    }
    _syncFromReport();
  }

  /// MedASR writes the live text and the final text; Parakeet reads each
  /// finished sentence as a second opinion (see docs/engine-layers.md).
  TwoPassController _newController(SpeechEngine fast, SpeechEngine recheck) =>
      TwoPassController(live: recheck, recheck: recheck, check: fast, lexicon: s.lexicon);

  @override
  void dispose() {
    // A report opened and left without a word is not kept.
    if (!_deleted) s.discardIfEmpty(report.id);
    _burstTimer?.cancel();
    unawaited(_mic?.stop());
    session.onChange = null;
    for (final c in _text.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  void _noteCursor(Section section) {
    if (_applying || !_focus[section]!.hasFocus) return;
    final sel = _text[section]!.selection;
    if (!sel.isValid) return;
    _cursorSection = section;
    _cursor = sel;
  }

  void _onSessionChange() {
    if (!mounted) return;
    _syncFromReport();
    // A word spoken over a selection is a correction the user may want remembered.
    while (_spokenOverSeen < session.spokenOver.length) {
      final over = session.spokenOver[_spokenOverSeen++];
      if (!over.sentence.rechecked) {
        _spokenOverSeen--;
        break;
      }
      final to = fitInline(over.sentence.text, before: 'x ', after: ' x');
      final pair = correctionFromEdit(over.replaced, to);
      if (pair != null) _offer = pair;
    }
    setState(() {});
  }

  // Makes the text boxes show the report. Called after voice or undo changes.
  void _syncFromReport() {
    _applying = true;
    for (final section in Section.values) {
      final c = _text[section]!, now = report.text(section);
      if (c.text == now) continue;
      final at = c.selection.isValid
          ? c.selection.baseOffset.clamp(0, now.length)
          : now.length;
      c.value = TextEditingValue(
        text: now,
        selection: TextSelection.collapsed(offset: at),
      );
    }
    _applying = false;
  }

  // The user typed. Turn the change into one report edit.
  void _typed(Section section, String now) {
    if (_applying) return;
    final old = report.text(section);
    if (old == now) return;
    var start = 0;
    while (start < old.length &&
        start < now.length &&
        old.codeUnitAt(start) == now.codeUnitAt(start)) {
      start++;
    }
    var oldEnd = old.length, nowEnd = now.length;
    while (oldEnd > start &&
        nowEnd > start &&
        old.codeUnitAt(oldEnd - 1) == now.codeUnitAt(nowEnd - 1)) {
      oldEnd--;
      nowEnd--;
    }
    try {
      session.userEdit(
        section,
        start,
        oldEnd - start,
        now.substring(start, nowEnd),
      );
      _checks = null;
      _watchBurst(section, old);
    } on ReportError catch (e) {
      _error = e.message;
      _syncFromReport();
    }
    setState(() {});
  }

  // When typing in one section stops for a moment, see whether a word was replaced.
  void _watchBurst(Section section, String before) {
    if (_burstSection != section) {
      _burstSection = section;
      _burstBefore = before;
    }
    _burstTimer?.cancel();
    _burstTimer = Timer(const Duration(milliseconds: 1500), endTypingBurst);
  }

  /// Ends the current burst of typing now. Public for tests.
  void endTypingBurst() {
    _burstTimer?.cancel();
    final section = _burstSection, before = _burstBefore;
    _burstSection = null;
    _burstBefore = null;
    if (section == null || before == null || !mounted) return;
    final pair = correctionFromEdit(before, report.text(section));
    if (pair != null) setState(() => _offer = pair);
  }

  Future<void> _startRecording() async {
    setState(() {
      _error = null;
      _loadingModels = true;
    });
    final Engines engines;
    try {
      engines = await s.engines();
    } on Object {
      if (!mounted) return;
      setState(() {
        _loadingModels = false;
        _error = s.models.allInstalled
            ? 'The speech models could not be loaded. Open Speech models and download them again.'
            : 'The speech models are not installed. Go back and open "Speech models".';
      });
      return;
    }
    if (!mounted) return;
    session.startRecording(_newController(engines.fast, engines.recheck));
    // Dictation goes where the cursor last was: over a selection, at the
    // cursor, or at the end of the section when the cursor is at the end.
    final sec = _cursorSection, sel = _cursor;
    if (sec != null &&
        sel != null &&
        sec == session.target &&
        sel.end <= report.text(sec).length &&
        sel.start < report.text(sec).length) {
      session.dictateAt(sec, sel.start, sel.end - sel.start);
    } else {
      session.dictateAtEnd();
    }
    final AudioSource source;
    if (widget.audioSource != null) {
      _mic = null;
      source = widget.audioSource!();
    } else {
      source = _mic = MicSource(device: s.settings.microphone);
    }
    setState(() {
      _loadingModels = false;
      _recording = true;
      _checks = null;
    });
    try {
      await session.run(source);
    } on Object {
      _error = 'The microphone could not be used. Check that it is connected and that Windows allows this app to use it (Settings, Privacy, Microphone).';
    }
    await _mic?.stop();
    session.dictateAtEnd();
    _cursor = null;
    if (!mounted) return;
    setState(() {
      _recording = false;
      _finishing = false;
    });
  }

  Future<void> _stopRecording() async {
    setState(() {
      _recording = false;
      _finishing = true;
    });
    await _mic?.stop();
  }

  void _guard(void Function() action) {
    try {
      action();
      _error = null;
      _checks = null;
    } on ReportError catch (e) {
      _error = e.message;
    }
    _syncFromReport();
    setState(() {});
  }

  void _target(Section section) {
    if (session.target == section) return;
    setState(() {
      session.target = section;
      _cursorSection = null;
      _cursor = null;
    });
  }

  void _runChecks() {
    setState(
      () => _checks = checkReport(
        textForChecks(report),
        sex: _sex,
        vocabulary: s.checkVocabulary,
      ),
    );
  }

  /// Asks for the PIN when one is set. Returns false if it was not given correctly.
  String? _pinProblem(String entered) =>
      s.settings.checkPin(entered) ? null : 'That PIN is not right.';

  Future<void> _sign() async {
    final checks = checkReport(
      textForChecks(report),
      sex: _sex,
      vocabulary: s.checkVocabulary,
    );
    setState(() => _checks = checks);
    final serious = checks.where((c) => c.severity != Severity.note).length;
    final pending = session.toReview.length;
    final known = s.settings.signerName;
    final name = TextEditingController(text: known ?? '');
    final pin = TextEditingController();
    var remember = known == null;
    String? pinError;
    final signer = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Sign report'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (pending > 0)
                  Text(
                    '$pending dictated sentence(s) still have words to check.',
                    style: TextStyle(color: context.rad.critical),
                  ),
                if (serious > 0)
                  Text(
                    'The report checks raised $serious point(s). They are listed on the right.',
                    style: TextStyle(color: context.rad.critical),
                  ),
                if (pending == 0 && serious == 0)
                  const Text('Nothing left to check.'),
                const SizedBox(height: 8),
                const Text(
                  'The checks are an aid. They miss errors and you remain responsible for the report.',
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('signer'),
                  controller: name,
                  autofocus: known == null,
                  // With a PIN the name is the one set for this computer.
                  readOnly: s.settings.hasPin && known != null,
                  decoration: const InputDecoration(
                    labelText: 'Signed by',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (known == null)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: remember,
                    onChanged: (v) => setDialog(() => remember = v ?? false),
                    title: const Text(
                      'Use this name for my reports on this computer',
                    ),
                  ),
                if (s.settings.hasPin) ...[
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('sign-pin'),
                    controller: pin,
                    autofocus: known != null,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'PIN',
                      errorText: pinError,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final problem = _pinProblem(pin.text);
                if (problem != null) return setDialog(() => pinError = problem);
                Navigator.pop(context, name.text.trim());
              },
              child: Text(pending + serious > 0 ? 'Sign anyway' : 'Sign'),
            ),
          ],
        ),
      ),
    );
    if (signer == null || !mounted) return;
    if (remember && signer.isNotEmpty) s.settings.signerName = signer;
    _guard(() => report.sign(signer));
  }

  Future<void> _reopen() async {
    final reason = TextEditingController(), pin = TextEditingController();
    String? pinError;
    final why = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Reopen signed report'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: reason,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Reason',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (s.settings.hasPin) ...[
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('reopen-pin'),
                    controller: pin,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'PIN',
                      errorText: pinError,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final problem = _pinProblem(pin.text);
                if (problem != null) return setDialog(() => pinError = problem);
                Navigator.pop(context, reason.text.trim());
              },
              child: const Text('Reopen'),
            ),
          ],
        ),
      ),
    );
    if (why == null || !mounted) return;
    _guard(() => report.reopen(why));
  }

  Future<void> _deleteDraft() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this draft?'),
        content: const SizedBox(
          width: 420,
          child: Text(
            'The draft and its history are removed from this computer. This cannot be undone.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-delete'),
            style: FilledButton.styleFrom(
              backgroundColor: context.rad.critical,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    s.deleteDraft(report.id);
    _deleted = true;
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _copy() async {
    await copyForAWhile(exportPlainText(report));
    _say(
      'Report copied. Paste it into your RIS, PACS or Word. It is cleared from the clipboard after 2 minutes.',
    );
  }

  Future<void> _saveRtf() async {
    try {
      final dir = await s.exportDirectory();
      final file = File(p.join(dir.path, '${report.id}.rtf'));
      await file.writeAsString(exportRtf(report), flush: true);
      _say('Saved for Word (this copy is not encrypted): ${file.path}');
    } on Object {
      _say(
        'Could not save the Word file. Check that the Documents folder can be written to.',
      );
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// Where [words] sit inside [sentence] in its section, or null.
  (int, int)? _find(SessionSentence sentence, String words) {
    final at = sentence.offset;
    if (at == null || words.trim().isEmpty) return null;
    final text = report.text(sentence.section);
    final end = (at + sentence.length).clamp(0, text.length);
    final i = text
        .substring(at, end)
        .toLowerCase()
        .indexOf(words.trim().toLowerCase());
    return i < 0 ? null : (at + i, at + i + words.trim().length);
  }

  String _kept(MergeDecision f) =>
      f.chosen == Chosen.rechecked ? f.rechecked : f.heard;
  String _other(MergeDecision f) =>
      f.chosen == Chosen.rechecked ? f.heard : f.rechecked;

  void _refreshMarks() {
    final marks = {for (final sec in Section.values) sec: <Mark>[]};
    for (final sentence in session.sentences) {
      if (sentence.aside) continue;
      if (sentence.needsReview) {
        for (final f in sentence.flags) {
          final r = _find(sentence, _kept(f));
          if (r != null) {
            marks[sentence.section]!.add(
              Mark(
                r.$1,
                r.$2,
                f.importance == Importance.critical ? 'critical' : 'review',
              ),
            );
          }
        }
      }
      for (final c in sentence.autoCorrected) {
        final r = _find(sentence, c.to);
        if (r != null) marks[sentence.section]!.add(Mark(r.$1, r.$2, 'auto'));
      }
    }
    for (final sec in Section.values) {
      _text[sec]!
        ..marks = marks[sec]!
        ..colors = context.rad;
    }
  }

  void _showSentence(SessionSentence sentence) {
    final at = sentence.offset;
    if (at == null) return;
    final c = _text[sentence.section]!;
    final end = (at + sentence.length).clamp(0, c.text.length);
    _focus[sentence.section]!.requestFocus();
    c.selection = TextSelection(
      baseOffset: at.clamp(0, end),
      extentOffset: end,
    );
  }

  // Swap the kept wording for the other engine's.
  void _useOther(SessionSentence sentence, MergeDecision f) {
    final r = _find(sentence, _kept(f));
    if (r == null || _other(f).trim().isEmpty) return;
    _guard(
      () => session.userEdit(
        sentence.section,
        r.$1,
        r.$2 - r.$1,
        _other(f).trim(),
      ),
    );
    session.markReviewed(sentence.number);
  }

  @override
  Widget build(BuildContext context) {
    final rad = context.rad;
    final signed = report.isSigned;
    final busy = _recording || _finishing || _loadingModels;
    // On a narrow window the copy button and the colour switch move into the menu.
    final narrow = MediaQuery.sizeOf(context).width < 1200;
    _refreshMarks();
    // F2 starts and stops dictation from anywhere in the report, like a dictation microphone's button.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f2): () {
          if (_recording) {
            unawaited(_stopRecording());
          } else if (!signed && !_finishing && !_loadingModels) {
            unawaited(_startRecording());
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(kToolbarHeight),
            child: Theme(
              data: headerTheme(),
              child: Builder(builder: (context) {
                final hrad = context.rad;
                return AppBar(
            title: Row(
              children: [
                const VaaniIcon(size: 26),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    ReportSummary.titleOf(report).isEmpty ? 'New report' : ReportSummary.titleOf(report),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                _StatusTag(
                  key: const Key('status-tag'),
                  text: signed ? (narrow ? 'Signed' : 'Signed · ${report.signedBy}') : 'Draft',
                  colour: signed ? hrad.ok : hrad.muted,
                ),
                if (!narrow) ...[
                  const SizedBox(width: 14),
                  Icon(Icons.lock_outline, size: 13, color: hrad.muted),
                  const SizedBox(width: 4),
                  Text(
                    'Saved, encrypted, on this PC',
                    style: TextStyle(fontSize: 12, color: hrad.muted),
                  ),
                ],
              ],
            ),
            actions: [
              if (!narrow) ...[
                OutlinedButton(
                  onPressed: _copy,
                  child: const Text('Copy to RIS'),
                ),
                const SizedBox(width: 8),
              ],
              if (signed)
                OutlinedButton(onPressed: _reopen, child: const Text('Reopen'))
              else
                FilledButton(
                  key: const Key('sign'),
                  onPressed: busy ? null : _sign,
                  child: const Text('Sign report'),
                ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                tooltip: 'More',
                onSelected: (v) => switch (v) {
                  'check' => _runChecks(),
                  'word' => unawaited(_saveRtf()),
                  'redo' => _guard(session.redo),
                  'copy' => unawaited(_copy()),
                  'theme' => s.settings.setDark(!s.settings.dark.value),
                  'mic' => _openMic(),
                  'delete' => unawaited(_deleteDraft()),
                  _ => null,
                },
                itemBuilder: (context) => [
                  if (narrow) ...[
                    const PopupMenuItem(
                      value: 'copy',
                      child: Text('Copy to RIS'),
                    ),
                    const PopupMenuDivider(),
                  ],
                  PopupMenuItem(
                    value: 'check',
                    enabled: !busy,
                    child: const Text('Check the report now'),
                  ),
                  const PopupMenuItem(
                    value: 'word',
                    child: Text('Save for Word'),
                  ),
                  PopupMenuItem(
                    value: 'redo',
                    enabled: report.canRedo && !busy,
                    child: const Text('Redo'),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'theme',
                    child: Text(s.settings.dark.value ? 'Light screen' : 'Dark screen'),
                  ),
                  PopupMenuItem(
                    value: 'mic',
                    enabled: !busy,
                    child: Text('Microphone: ${s.settings.microphone?.label ?? 'Windows default'}'),
                  ),
                  if (!signed) ...[
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'delete',
                      enabled: !busy,
                      child: Text(
                        'Delete draft',
                        style: TextStyle(color: hrad.critical),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(width: 12),
            ],
          );
              }),
            ),
          ),
          body: Column(
            children: [
              if (_loadNote != null)
                _Notice(
                  _loadNote!,
                  onClose: () => setState(() => _loadNote = null),
                ),
              if (_error != null)
                _Notice(
                  _error!,
                  error: true,
                  onClose: () => setState(() => _error = null),
                ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _editor(signed)),
                    Container(
                      width: 340,
                      decoration: BoxDecoration(
                        color: rad.panel,
                        border: Border(left: BorderSide(color: rad.line)),
                      ),
                      child: _sidePanel(),
                    ),
                  ],
                ),
              ),
              _dictationBar(signed, busy),
            ],
          ),
        ),
      ),
    );
  }

  Widget _editor(bool signed) {
    final rad = context.rad;
    final onPage = rad.page != null;
    final body = TextStyle(
      fontSize: onPage ? 17 : 16,
      height: 1.7,
      fontFamily: appFont,
      fontFamilyFallback: appFontFallback,
      color: Theme.of(context).colorScheme.onSurface,
    );
    final sections = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final section in Section.values)
          _sectionBlock(section, signed, body),
      ],
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 22),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: onPage
              ? Container(
                  padding: const EdgeInsets.fromLTRB(44, 34, 52, 30),
                  decoration: BoxDecoration(
                    color: rad.page,
                    border: Border.all(color: rad.line),
                    borderRadius: BorderRadius.circular(6),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.35 : 0.07), blurRadius: 18, offset: const Offset(0, 4)),
                    ],
                  ),
                  child: sections,
                )
              : sections,
        ),
      ),
    );
  }

  /// One section of the report: its name, where dictation goes, and its text.
  Widget _sectionBlock(Section section, bool signed, TextStyle body) {
    final rad = context.rad;
    final primary = Theme.of(context).colorScheme.primary;
    final here = session.target == section && !signed;
    final empty = (_text[section]?.text ?? '').trim().isEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.only(left: 14),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: here ? primary : Colors.transparent, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 30,
            child: Row(
              children: [
                Text(
                  _sectionNames[section]!.toUpperCase(),
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1, color: here ? primary : rad.muted),
                ),
                const SizedBox(width: 10),
                if (here)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(4)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(_recording ? Icons.graphic_eq : Icons.mic, size: 12, color: primary),
                      const SizedBox(width: 4),
                      Text(_recording ? 'Dictating here' : 'Dictation goes here', style: TextStyle(fontSize: 11, color: primary, fontWeight: FontWeight.w600)),
                    ]),
                  )
                else if (!signed)
                  TextButton(
                    key: Key('target-${section.name}'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 24),
                      foregroundColor: rad.muted,
                      textStyle: const TextStyle(fontSize: 11.5),
                    ),
                    onPressed: () => _target(section),
                    child: const Text('Dictate here'),
                  ),
                const SizedBox(width: 10),
                Expanded(child: Divider(color: rad.line.withValues(alpha: 0.7), height: 1)),
              ],
            ),
          ),
          TextField(
            key: Key('section-${section.name}'),
            controller: _text[section],
            focusNode: _focus[section],
            readOnly: signed,
            minLines: section == Section.findings ? 3 : 1,
            maxLines: null,
            style: body,
            onChanged: (v) => _typed(section, v),
            onTap: () => _target(section),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.only(bottom: 12),
              hintText: signed ? null : (here ? 'Dictate or type here.' : (empty ? 'Empty' : null)),
              hintStyle: (here ? body : body.copyWith(fontSize: 14)).copyWith(color: rad.muted.withValues(alpha: here ? 0.75 : 0.55)),
            ),
          ),
        ],
      ),
    );
  }

  /// One-click macros and templates, in the side panel's free space.
  Widget _quickInsert() {
    final rad = context.rad;
    final busy = _recording || _finishing || _loadingModels;
    final macros = s.macros.all;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
            child: Text('Insert into ${_sectionNames[session.target]}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => WordsPage(services: s, startOnMacros: true)))
                .then((_) => mounted ? setState(() {}) : null),
            child: Text(macros.isEmpty ? 'Add macros' : 'Edit'),
          ),
        ]),
        if (macros.isEmpty)
          Text('Macros you save appear here for one click, and can be said as "macro" and the name.', style: TextStyle(fontSize: 12.5, color: rad.muted))
        else
          for (final m in macros.take(6))
            InkWell(
              key: Key('quick-macro-${m.name}'),
              borderRadius: BorderRadius.circular(6),
              onTap: busy ? null : () => _guard(() => report.append(session.target, m.text, source: Source.macro)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(children: [
                  Icon(Icons.add_circle_outline, size: 16, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                      Text(m.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: rad.muted)),
                    ]),
                  ),
                ]),
              ),
            ),
        if (macros.length > 6) Text('${macros.length - 6} more in the Macro menu below.', style: TextStyle(fontSize: 12, color: rad.muted)),
      ],
    );
  }

  void _openMic() => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => MicPage(services: s)))
      .then((_) => mounted ? setState(() {}) : null);

  /// A menu button in the bottom bar: a label and a small arrow.
  Widget _menuLabel(String text, {required bool enabled}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 40,
      padding: const EdgeInsets.only(left: 14, right: 8),
      decoration: BoxDecoration(
        border: Border.all(color: enabled ? scheme.outline : scheme.outline.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(text, style: TextStyle(fontSize: 14, color: enabled ? null : context.rad.muted)),
        const SizedBox(width: 4),
        Icon(Icons.arrow_drop_down, size: 20, color: enabled ? null : context.rad.muted),
      ]),
    );
  }

  Widget _dictationBar(bool signed, bool busy) {
    final rad = context.rad;
    final status = _loadingModels
        ? 'Loading the speech models...'
        : _finishing
        ? 'Finishing the last sentence...'
        : _recording
        ? 'Listening · ${_sectionNames[session.target]}'
        : signed
        ? 'This report is signed.'
        : 'Press the microphone to dictate into ${_sectionNames[session.target]}.';
    final signedNote = 'Signed by ${report.signedBy}. Reopen it from the top bar to make changes.';
    final detail = _recording
        ? (session.liveText.isEmpty
              ? 'Each sentence is re-checked about a second after you pause.'
              : session.liveText)
        : signed
        ? signedNote
        : '${s.settings.microphone?.label ?? 'Windows default microphone'}  ·  F2 starts and stops  ·  select a word and dictate to replace it';
    return Container(
      decoration: BoxDecoration(
        color: rad.bar,
        border: Border(top: BorderSide(color: rad.line)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          _LevelRing(
            level: _recording ? _mic?.level : null,
            colour: rad.stop,
            child: SizedBox(
            width: 56,
            height: 56,
            child: _recording
                ? FilledButton(
                    key: const Key('stop'),
                    style: FilledButton.styleFrom(
                      backgroundColor: rad.stop,
                      foregroundColor: Colors.white,
                      shape: const CircleBorder(),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: _stopRecording,
                    child: const Icon(
                      Icons.stop,
                      semanticLabel: 'Stop dictation',
                    ),
                  )
                : FilledButton(
                    key: const Key('dictate'),
                    style: FilledButton.styleFrom(
                      shape: const CircleBorder(),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: signed || _finishing || _loadingModels
                        ? null
                        : _startRecording,
                    child: const Icon(Icons.mic, size: 26, semanticLabel: 'Dictate'),
                  ),
          ),
          ),
          const SizedBox(width: 14),
          if (_recording && _mic != null) ...[
            _LevelBars(level: _mic!.level, colour: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  if (_recording) ...[
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: rad.stop, shape: BoxShape.circle)),
                    const SizedBox(width: 7),
                  ],
                  Flexible(
                    child: Text(
                      status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (session.sentences.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    Text(
                      '${session.sentences.length} sentence${session.sentences.length == 1 ? '' : 's'} this session',
                      style: TextStyle(fontSize: 12, color: rad.muted),
                    ),
                  ],
                ]),
                const SizedBox(height: 2),
                Text(
                  detail,
                  key: const Key('live-text'),
                  maxLines: _recording && session.liveText.isNotEmpty ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: _recording && session.liveText.isNotEmpty ? 15 : 13,
                    height: 1.35,
                    color: _recording && session.liveText.isNotEmpty ? null : rad.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          PopupMenuButton<ReportTemplate>(
            key: const Key('template-menu'),
            tooltip: 'Insert a normal template',
            enabled: !signed && !busy,
            onSelected: (t) => _guard(() => applyTemplate(report, t)),
            itemBuilder: (context) {
              final byModality = <String, List<ReportTemplate>>{};
              for (final t in s.templates) {
                byModality.putIfAbsent(t.modality, () => []).add(t);
              }
              return [
                for (final e in byModality.entries) ...[
                  PopupMenuItem<ReportTemplate>(
                    enabled: false,
                    height: 30,
                    child: Text(e.key, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: context.rad.muted)),
                  ),
                  for (final t in e.value)
                    PopupMenuItem(value: t, height: 38, child: Text(t.name.replaceFirst(RegExp(r',\s*normal$'), ''))),
                ],
              ];
            },
            child: _menuLabel('Template', enabled: !signed && !busy),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<Macro?>(
            key: const Key('macro-menu'),
            tooltip: 'Insert a macro',
            enabled: !signed && !busy,
            onSelected: (m) {
              if (m == null) {
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => WordsPage(services: s, startOnMacros: true)))
                    .then((_) => mounted ? setState(() {}) : null);
              } else {
                _guard(() => report.append(session.target, m.text, source: Source.macro));
              }
            },
            itemBuilder: (context) => [
              for (final m in s.macros.all)
                PopupMenuItem<Macro?>(
                  value: m,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(m.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(m.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: context.rad.muted)),
                    ]),
                  ),
                ),
              if (s.macros.all.isNotEmpty) const PopupMenuDivider(),
              PopupMenuItem<Macro?>(value: null, child: Text(s.macros.all.isEmpty ? 'No macros yet. Add some...' : 'Edit macros...')),
            ],
            child: _menuLabel('Macro', enabled: !signed && !busy),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: report.canUndo && !busy
                ? () => _guard(session.undo)
                : null,
            child: const Text('Undo'),
          ),
        ],
      ),
    );
  }

  Widget _sidePanel() {
    final rad = context.rad;
    final review = session.toReview, asides = session.asides;
    final unknown = report.isSigned
        ? const <String>[]
        : unknownWords(
            '${report.text(Section.findings)} ${report.text(Section.impression)}',
            s.lexicon,
          ).take(8).toList();
    final offer = _offer;
    final small = TextStyle(fontSize: 13, color: rad.muted);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                report.isSigned ? 'Signed' : 'Before signing',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: review.isEmpty ? rad.soft.withValues(alpha: 0.6) : rad.reviewFill,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                review.isEmpty ? 'nothing to check' : '${review.length} to check',
                key: const Key('open-count'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: review.isEmpty ? rad.muted : rad.review),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (review.isEmpty && offer == null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.check_circle_outline, size: 18, color: session.sentences.isEmpty ? rad.muted : rad.ok),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  report.isSigned
                      ? 'Signed by ${report.signedBy}. The text is locked.'
                      : session.sentences.isEmpty
                      ? 'Doubtful words are listed here as you dictate, and marked in the report.'
                      : 'Every dictated sentence was checked by both engines; nothing needs a look.',
                  style: small,
                ),
              ),
            ],
          ),
        if (review.isEmpty && offer == null) const SizedBox(height: 10),
        for (final sentence in review) ...[
          _reviewCard(sentence),
          const SizedBox(height: 10),
        ],
        if (offer != null) ...[_offerCard(offer), const SizedBox(height: 10)],
        if (session.failures.any((f) => f.stage != 'check')) ...[
          Text(
            'A speech engine failed ${session.failures.where((f) => f.stage != 'check').length} time(s). The text already shown was kept, but those sentences were not re-checked.',
            style: TextStyle(fontSize: 13, color: rad.critical),
          ),
          const SizedBox(height: 10),
        ],
        if (session.failures.any((f) => f.stage == 'check')) ...[
          Text(
            failedCheckNotice(session.failures.where((f) => f.stage == 'check').length),
            style: TextStyle(fontSize: 13, color: rad.critical),
          ),
          const SizedBox(height: 10),
        ],
        for (final a in asides) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
            decoration: BoxDecoration(
              color: rad.soft.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Side remark kept out: "${a.text}"',
                    style: small,
                  ),
                ),
                TextButton(
                  onPressed: () => _guard(() => session.restoreAside(a.number)),
                  child: const Text('Put back'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (unknown.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'Not in the vocabulary. Add a word if it is spelt correctly.',
            style: small,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final w in unknown)
                ActionChip(
                  avatar: const Icon(Icons.add, size: 16),
                  label: Text(w),
                  onPressed: () => setState(() => s.words.add(w)),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (_checks != null) ...[
          const SizedBox(height: 6),
          const Text(
            'Report checks',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          if (_checks!.isEmpty)
            Text(
              'The checks found nothing. They do not catch every error.',
              style: small,
            ),
          for (final c in _checks!) ...[
            _checkCard(c),
            const SizedBox(height: 8),
          ],
        ],
        if (!report.isSigned) ...[
          const SizedBox(height: 14),
          Divider(color: rad.line, height: 1),
          const SizedBox(height: 14),
          _quickInsert(),
        ],
        const SizedBox(height: 14),
        Divider(color: rad.line, height: 1),
        const SizedBox(height: 14),
        Row(children: [
          const Expanded(child: Text('Report checks', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
          if (!report.isSigned)
            TextButton(
              key: const Key('check-now'),
              onPressed: _recording || _finishing ? null : _runChecks,
              child: const Text('Check now'),
            ),
        ]),
        Text(
          'Impression against findings: side, present or absent, sizes, sex. They also run when you sign, and do not catch every error.',
          style: TextStyle(fontSize: 12, color: rad.muted),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Text('Patient', style: small),
          const SizedBox(width: 10),
          Expanded(
            child: SegmentedButton<String?>(
              key: const Key('patient-sex'),
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact, textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12.5))),
              segments: const [
                ButtonSegment(value: null, label: Text('Not given')),
                ButtonSegment(value: 'female', label: Text('Female')),
                ButtonSegment(value: 'male', label: Text('Male')),
              ],
              selected: {_sex},
              onSelectionChanged: (v) => setState(() {
                _sex = v.first;
                _checks = null;
              }),
            ),
          ),
        ]),
      ],
    );
  }

  Widget _reviewCard(SessionSentence sentence) {
    final rad = context.rad;
    final critical = sentence.hasCritical;
    final colour = critical ? rad.critical : rad.review;
    final small = TextStyle(fontSize: 13, color: rad.muted);
    return Container(
      key: Key('review-${sentence.number}'),
      decoration: BoxDecoration(
        color: rad.card,
        border: Border.all(color: colour, width: critical ? 1.5 : 1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showSentence(sentence),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final f in sentence.flags)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              f.importance == Importance.critical
                                  ? 'SIDE, NUMBER OR NEGATION'
                                  : 'TWO POSSIBLE WORDS',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1,
                                color: f.importance == Importance.critical
                                    ? rad.critical
                                    : rad.review,
                              ),
                            ),
                            Text(
                              _kept(f).isEmpty ? 'Nothing written' : _kept(f),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              _other(f).isEmpty
                                  ? 'The other engine heard nothing here.'
                                  : 'The other engine heard "${_other(f)}".',
                              style: small,
                            ),
                          ],
                        ),
                      ),
                      if (_other(f).trim().isNotEmpty &&
                          _find(sentence, _kept(f)) != null)
                        TextButton(
                          onPressed: () => _useOther(sentence, f),
                          child: const Text('Use the other'),
                        ),
                    ],
                  ),
                ),
              if (sentence.suggestion != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    'You edited this sentence, so the re-check was not applied. It read: "${sentence.suggestion}"',
                    style: small,
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: rad.soft,
                    foregroundColor: Theme.of(context).colorScheme.onSurface,
                  ),
                  onPressed: () => session.markReviewed(sentence.number),
                  child: const Text('Correct as written'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _offerCard(({String from, String to}) offer) {
    final rad = context.rad;
    final scheme = Theme.of(context).colorScheme;
    final why = Corrections.whyNot(offer.from, offer.to);
    final small = TextStyle(fontSize: 13, color: rad.muted);
    return Container(
      key: const Key('correction-offer'),
      decoration: BoxDecoration(
        color: rad.card,
        border: Border.all(color: scheme.primary),
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'YOU CORRECTED A WORD',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '"${offer.from}" → "${offer.to}"',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            why ?? 'Should the app make this correction by itself from now on?',
            style: small,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (why == null)
                Expanded(
                  child: FilledButton(
                    key: const Key('always-correct'),
                    onPressed: () {
                      s.corrections.add(offer.from, offer.to);
                      for (final w in offer.to.toLowerCase().split(
                        RegExp(r"[^a-z0-9'-]+"),
                      )) {
                        if (w.length >= 3 && !s.lexicon.knows(w)) {
                          s.words.add(w);
                        }
                      }
                      setState(() => _offer = null);
                      _say(
                        'Remembered: "${offer.from}" will be written as "${offer.to}".',
                      );
                    },
                    child: const Text('Always correct'),
                  ),
                ),
              if (why == null) const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => setState(() => _offer = null),
                child: Text(why == null ? 'Just this once' : 'OK'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _checkCard(CheckFlag c) {
    final rad = context.rad;
    final colour = switch (c.severity) {
      Severity.high => rad.critical,
      Severity.medium => rad.review,
      Severity.note => rad.muted,
    };
    return Container(
      decoration: BoxDecoration(
        color: rad.card,
        border: Border.all(color: rad.line),
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            c.message,
            style: TextStyle(color: colour, fontWeight: FontWeight.w600),
          ),
          for (final e in c.evidence)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(e, style: TextStyle(fontSize: 12, color: rad.muted)),
            ),
        ],
      ),
    );
  }
}

/// A ring round the microphone button that grows with the sound level while recording.
class _LevelRing extends StatelessWidget {
  const _LevelRing({required this.level, required this.colour, required this.child});
  final ValueListenable<double>? level;
  final Color colour;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final l = level;
    if (l == null) return Padding(padding: const EdgeInsets.all(5), child: child);
    return ValueListenableBuilder<double>(
      valueListenable: l,
      builder: (_, v, c) => Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: colour.withValues(alpha: 0.25 + 0.6 * v.clamp(0, 1)), width: 2 + 3 * v.clamp(0, 1)),
        ),
        child: c,
      ),
      child: child,
    );
  }
}

/// Five bars showing the microphone level.
class _LevelBars extends StatelessWidget {
  const _LevelBars({required this.level, required this.colour});
  final ValueListenable<double> level;
  final Color colour;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
        valueListenable: level,
        builder: (_, v, _) => SizedBox(
          height: 28,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 5; i++)
                Container(
                  width: 4,
                  margin: const EdgeInsets.only(right: 3),
                  height: 6 + 22 * ((v * 5 - i).clamp(0, 1)),
                  decoration: BoxDecoration(
                    color: v * 5 > i ? colour : context.rad.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          ),
        ),
      );
}

/// A small tag in the header: Draft or Signed.
class _StatusTag extends StatelessWidget {
  const _StatusTag({super.key, required this.text, required this.colour});
  final String text;
  final Color colour;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          border: Border.all(color: colour.withValues(alpha: 0.5)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: colour, fontWeight: FontWeight.w600)),
      );
}

class _Notice extends StatelessWidget {
  const _Notice(this.text, {this.error = false, required this.onClose});
  final String text;
  final bool error;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final rad = context.rad;
    return Material(
      color: error ? rad.criticalFill : rad.soft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            Expanded(child: SelectableText(text)),
            IconButton(
              tooltip: 'Close',
              onPressed: onClose,
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoEngine implements SpeechEngine {
  @override
  String get name => 'none';
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) async => '';
}
