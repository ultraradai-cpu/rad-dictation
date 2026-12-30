import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:rad_checks/rad_checks.dart';
import 'package:rad_core/rad_core.dart';

import 'brand.dart';
import 'float_host.dart';
import 'mic_source.dart';
import 'services.dart';
import 'theme.dart';
import 'ui.dart';

/// Floating mode: a small window that stays on top of another program (a
/// PACS, a RIS, Word) and types each re-checked sentence where the cursor is.
///
/// A sentence is typed only after the re-check, because text already typed
/// into another program cannot be corrected from here. Everything dictated
/// is also kept in an encrypted report on this computer as a backup.
class FloatPage extends StatefulWidget {
  const FloatPage({
    super.key,
    required this.services,
    required this.host,
    this.audioSource,
  });

  final AppServices services;
  final FloatHost host;

  /// Replaces the microphone. For tests.
  final AudioSource Function()? audioSource;

  @override
  State<FloatPage> createState() => FloatPageState();
}

class FloatPageState extends State<FloatPage> {
  late final Report report;
  late final DictationSession session;
  late FloatLayout _layout;
  var _expanded = false;

  /// The layout options, shown inside the window: a pop-up menu would be cut off by the small window.
  var _menuOpen = false;
  MicSource? _mic;
  var _recording = false;
  var _finishing = false;
  var _loading = false;
  String? _error;

  final Set<int> _typed = {};
  Future<void> _typing = Future.value();

  /// Sentences that could not be typed into the other program.
  final List<String> untyped = [];

  /// Sentences typed into the other program, oldest first.
  final List<String> typedLog = [];

  AppServices get s => widget.services;

  @override
  void initState() {
    super.initState();
    _layout = s.settings.floatLayout;
    report = s.store.create(s.newReportId(null, 'f'));
    session = DictationSession(
      report: report,
      controller: _controller(_Silent(), _Silent()),
      corrections: s.corrections,
      macros: s.macros,
    )..onChange = _changed;
    unawaited(_place());
  }

  /// MedASR writes the live text and the final text; Parakeet is the second opinion.
  TwoPassController _controller(SpeechEngine fast, SpeechEngine recheck) =>
      TwoPassController(live: recheck, recheck: recheck, check: fast, lexicon: s.lexicon);

  // How tall the list of words to check is: a heading line, then a row per word.
  double get _listHeight {
    if (_menuOpen) return 8 + 40.0 * _menuItems.length;
    final rows = _doubts + (untyped.isEmpty ? 0 : 1) + (session.failures.isEmpty ? 0 : 1);
    if (rows == 0) return 60;
    if (_layout == FloatLayout.strip) return 34 + 40.0 * ((rows + 2) ~/ 3) + 6;
    return 34 + 40.0 * rows + 6;
  }

  var _placedHeight = -1.0;
  Future<void> _place() {
    _placedHeight = _listHeight;
    return widget.host.enter(
      _layout,
      expanded: _showChecks,
      listHeight: _placedHeight,
    );
  }

  // The side panel always has room for the checks; the others open on demand.
  bool get _showChecks => _layout == FloatLayout.side || _expanded || _menuOpen;

  @override
  void dispose() {
    s.discardIfEmpty(report.id);
    session.onChange = null;
    unawaited(_mic?.stop());
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    for (final sentence in session.sentences) {
      if (!sentence.rechecked ||
          sentence.aside ||
          _typed.contains(sentence.number) ||
          sentence.text.isEmpty) {
        continue;
      }
      _typed.add(sentence.number);
      final text = '${sentence.text} ';
      // One sentence at a time, in order.
      _typing = _typing.then((_) async {
        final ok = await widget.host.type(text);
        if (!mounted) return;
        setState(() {
          ok ? typedLog.add(text.trim()) : untyped.add(text.trim());
          // The same impression-against-findings checks as the report screen, on what has been typed so far.
          _checkFlags = [
            for (final f in checkReport(
              typedLog.join(' '),
              vocabulary: s.checkVocabulary,
            ))
              if (f.severity != Severity.note &&
                  !_seenChecks.contains(f.message))
                f,
          ];
        });
      });
    }
    // The list grew or shrank: fit the window to it.
    if (_showChecks && _listHeight != _placedHeight) unawaited(_place());
    // Nothing left to check: close the list again.
    if (_expanded &&
        !_menuOpen &&
        session.toReview.isEmpty &&
        untyped.isEmpty) {
      unawaited(_setExpanded(false));
    }
    setState(() {});
  }

  Future<void> _setExpanded(bool value) async {
    if (_expanded == value) return;
    setState(() => _expanded = value);
    await _place();
  }

  Future<void> _setLayout(FloatLayout layout) async {
    s.settings.floatLayout = layout;
    setState(() => _layout = layout);
    await _place();
  }

  Future<void> _start() async {
    setState(() {
      _error = null;
      _loading = true;
    });
    final Engines engines;
    try {
      engines = await s.engines();
    } on Object {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = s.models.allInstalled
              ? 'The speech models could not be loaded. Open Speech models and download them again.'
              : 'Install the speech models in the full window first.';
        });
      }
      return;
    }
    if (!mounted) return;
    session.startRecording(_controller(engines.fast, engines.recheck));
    final AudioSource source;
    if (widget.audioSource != null) {
      _mic = null;
      source = widget.audioSource!();
    } else {
      source = _mic = MicSource(device: s.settings.microphone);
    }
    setState(() {
      _loading = false;
      _recording = true;
    });
    try {
      await session.run(source);
    } on Object {
      _error = 'The microphone could not be used. Check that it is connected and that Windows allows this app to use it (Settings, Privacy, Microphone).';
    }
    await _mic?.stop();
    if (mounted) {
      setState(() {
        _recording = false;
        _finishing = false;
      });
    }
  }

  Future<void> _stop() async {
    setState(() {
      _recording = false;
      _finishing = true;
    });
    await _mic?.stop();
  }

  Future<void> _close() async {
    await _mic?.stop();
    await widget.host.leave();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _copyUntyped() async {
    await copyForAWhile(untyped.join(' '));
    setState(untyped.clear);
  }

  /// One or two words for the state.
  String get _title {
    if (_error != null) return 'Problem';
    if (_loading) return 'Loading...';
    if (_finishing) return 'Finishing...';
    return _recording ? 'Listening' : 'Ready';
  }

  /// The line under the state: what to do, what is being heard, or what was typed.
  String get _detail {
    if (_error != null) return _error!;
    if (_loading) return 'Loading the speech models.';
    if (_recording) {
      if (session.liveText.isNotEmpty) return session.liveText;
      final target = widget.host.targetTitle;
      return target == null
          ? 'Speak. Each sentence is typed when you pause.'
          : 'Typing into $target';
    }
    if (typedLog.isNotEmpty) return 'Typed: ${typedLog.last}';
    return 'Click your report box, then the mic.';
  }

  /// Points the report checks raised on the typed text, and those already seen.
  List<CheckFlag> _checkFlags = const [];
  final Set<String> _seenChecks = {};

  int get _doubts =>
      _checkFlags.length +
      session.toReview.fold(
        0,
        (n, s) => n + (s.flags.isEmpty ? 1 : s.flags.length),
      );

  @override
  Widget build(BuildContext context) {
    final rad = context.rad;
    final side = _layout == FloatLayout.side;
    final count = _doubts + (untyped.isEmpty ? 0 : 1) + (session.failures.isEmpty ? 0 : 1);
    final mic = SizedBox(
      width: 48,
      height: 48,
      child: _recording
          ? FilledButton(
              key: const Key('float-stop'),
              style: FilledButton.styleFrom(
                backgroundColor: rad.stop,
                foregroundColor: Colors.white,
                shape: const CircleBorder(),
                padding: EdgeInsets.zero,
              ),
              onPressed: _stop,
              child: const Icon(Icons.stop, semanticLabel: 'Stop dictation'),
            )
          : FilledButton(
              key: const Key('float-dictate'),
              style: FilledButton.styleFrom(
                shape: const CircleBorder(),
                padding: EdgeInsets.zero,
              ),
              onPressed: _finishing || _loading ? null : _start,
              child: const Icon(Icons.mic, semanticLabel: 'Dictate'),
            ),
    );
    final countLabel = count == 0
        ? const SizedBox.shrink()
        : TextButton(
            key: const Key('float-count'),
            onPressed: side ? null : () => _setExpanded(!_expanded),
            style: TextButton.styleFrom(
              backgroundColor: rad.reviewFill,
              foregroundColor: rad.review,
              disabledForegroundColor: rad.review,
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            child: Text(
              '$count to check',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          );
    final menu = IconButton(
      key: const Key('float-menu'),
      onPressed: _toggleMenu,
      isSelected: _menuOpen,
      icon: Icon(
        Icons.more_vert,
        color: rad.muted,
        semanticLabel: 'Layout and close',
      ),
      selectedIcon: Icon(
        Icons.close,
        color: rad.muted,
        semanticLabel: 'Close the layout list',
      ),
    );
    final status = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: _error != null ? rad.critical : null,
          ),
        ),
        Text(
          _detail,
          key: const Key('float-live'),
          maxLines: side ? 4 : 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.35,
            color: _error != null ? rad.critical : rad.muted,
            fontStyle: _recording && session.liveText.isNotEmpty
                ? FontStyle.italic
                : null,
          ),
        ),
      ],
    );
    // A grip to drag the window by. The side panel and the strip are fixed to an edge instead.
    final grip = _layout == FloatLayout.pill || _layout == FloatLayout.bar
        ? MouseRegion(
            cursor: SystemMouseCursors.move,
            child: widget.host.dragArea(
              child: SizedBox(
                key: const Key('float-grip'),
                width: 20,
                height: 48,
                child: Icon(
                  Icons.drag_indicator,
                  size: 18,
                  color: rad.muted,
                  semanticLabel: 'Drag to move the window',
                ),
              ),
            ),
          )
        : const SizedBox.shrink();
    final level = _recording && _mic != null
        ? Padding(
            padding: const EdgeInsets.only(left: 10),
            child: SizedBox(
              width: 36,
              child: ValueListenableBuilder<double>(
                valueListenable: _mic!.level,
                builder: (_, v, _) =>
                    LinearProgressIndicator(value: v, minHeight: 4),
              ),
            ),
          )
        : const SizedBox.shrink();

    final Widget body;
    if (side) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              VaaniMark(
                size: 18,
                onBlue: Theme.of(context).brightness == Brightness.dark,
              ),
              const SizedBox(width: 6),
              const Muted('Vaani', size: 13),
              const Spacer(),
              menu,
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              mic,
              level,
              const SizedBox(width: 12),
              Expanded(child: status),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: rad.line),
          Expanded(
            child: _menuOpen
                ? _menuPanel()
                : ListView(
                    children: [
                      if (count > 0) ...[
                        const SizedBox(height: 12),
                        ..._checkRows(),
                      ],
                      if (typedLog.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 16, bottom: 6),
                          child: Text(
                            'TYPED',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: rad.muted,
                            ),
                          ),
                        ),
                        for (final t in typedLog.reversed.take(12))
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: rad.line),
                              ),
                            ),
                            child: Text(
                              t,
                              style: const TextStyle(fontSize: 13, height: 1.4),
                            ),
                          ),
                      ],
                      if (count == 0 && typedLog.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 14),
                          child: Muted(
                            'Typed sentences and words to check appear here.',
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      );
    } else {
      final bar = SizedBox(
        height: 52,
        child: Row(
          children: [
            grip,
            mic,
            level,
            const SizedBox(width: 12),
            Expanded(child: status),
            const SizedBox(width: 8),
            countLabel,
            menu,
          ],
        ),
      );
      body = _showChecks
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _menuOpen ? _menuPanel() : _checks()),
                Divider(height: 1, color: rad.line),
                const SizedBox(height: 6),
                bar,
              ],
            )
          : bar;
    }
    return Scaffold(
      backgroundColor: rad.bar,
      body: Container(
        decoration: BoxDecoration(border: Border.all(color: rad.line)),
        padding: EdgeInsets.fromLTRB(
          side ? 14 : 8,
          side ? 10 : 6,
          side ? 10 : 6,
          side ? 10 : 6,
        ),
        child: body,
      ),
    );
  }

  Future<void> _toggleMenu() async {
    setState(() => _menuOpen = !_menuOpen);
    await _place();
  }

  /// The entries of the layout menu: (label, chosen, action).
  List<(String, bool, Future<void> Function())> get _menuItems => [
    for (final l in FloatLayout.values)
      (l.label, l == _layout, () => _setLayout(l)),
    if (_layout == FloatLayout.side)
      (
        s.settings.floatPlacement.sideOnLeft
            ? 'Move to the right edge'
            : 'Move to the left edge',
        false,
        () async {
          s.settings.floatPlacement = s.settings.floatPlacement.withEdges(
            sideOnLeft: !s.settings.floatPlacement.sideOnLeft,
          );
        },
      ),
    if (_layout == FloatLayout.strip)
      (
        s.settings.floatPlacement.stripOnTop
            ? 'Move to the bottom'
            : 'Move to the top',
        false,
        () async {
          s.settings.floatPlacement = s.settings.floatPlacement.withEdges(
            stripOnTop: !s.settings.floatPlacement.stripOnTop,
          );
        },
      ),
    ('Back to the full window', false, _close),
  ];

  Widget _menuPanel() {
    final rad = context.rad;
    return ListView(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      children: [
        for (final (label, chosen, act) in _menuItems)
          InkWell(
            key: Key('float-menu-$label'),
            onTap: () async {
              final closing = label == 'Back to the full window';
              setState(() => _menuOpen = false);
              await act();
              if (!closing && mounted) await _place();
            },
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: rad.line)),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 26,
                    child: chosen
                        ? Icon(
                            Icons.check,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary,
                          )
                        : null,
                  ),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: chosen ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// The words to check, under the bar or above it.
  Widget _checks() {
    final rows = _checkRows();
    if (rows.isEmpty) return const Center(child: Muted('Nothing to check.'));
    if (_layout == FloatLayout.strip) {
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            rows.first,
            Wrap(
              spacing: 28,
              children: [
                for (final r in rows.skip(1)) SizedBox(width: 420, child: r),
              ],
            ),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
      children: rows,
    );
  }

  List<Widget> _checkRows() {
    final rad = context.rad;
    String kept(MergeDecision f) =>
        f.chosen == Chosen.rechecked ? f.rechecked : f.heard;
    String other(MergeDecision f) =>
        f.chosen == Chosen.rechecked ? f.heard : f.rechecked;
    final stacked =
        _layout == FloatLayout.side; // narrow: the note goes under the word
    Widget line({
      required Widget lead,
      required String note,
      required Widget action,
      Color? noteColour,
    }) {
      final noteText = Text(
        note,
        maxLines: stacked ? 3 : 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13,
          height: 1.35,
          color: noteColour ?? rad.muted,
        ),
      );
      return Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: EdgeInsets.symmetric(vertical: stacked ? 6 : 0),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: rad.line)),
        ),
        child: Row(
          children: stacked
              ? [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [lead, const SizedBox(height: 2), noteText],
                    ),
                  ),
                  action,
                ]
              : [
                  lead,
                  const SizedBox(width: 10),
                  Expanded(child: noteText),
                  action,
                ],
        ),
      );
    }

    final out = <Widget>[
      if (_layout != FloatLayout.side)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Muted(
            'Already typed. If a word is wrong, correct it in the other program.',
            size: 12.5,
          ),
        ),
      if (untyped.isNotEmpty)
        line(
          lead: Icon(Icons.error_outline, size: 18, color: rad.critical),
          note:
              '${untyped.length} sentence${untyped.length == 1 ? '' : 's'} could not be typed into the other program.',
          noteColour: rad.critical,
          action: TextButton(
            key: const Key('float-copy'),
            onPressed: _copyUntyped,
            child: const Text('Copy'),
          ),
        ),
    ];
    if (session.failures.isNotEmpty) {
      final checks = session.failures.where((f) => f.stage == 'check').length;
      out.add(
        line(
          lead: Icon(Icons.error_outline, size: 18, color: rad.critical),
          note: checks == session.failures.length
              ? failedCheckNotice(checks)
              : 'A speech engine failed ${session.failures.length} time(s). Read what was typed carefully.',
          noteColour: rad.critical,
          action: const SizedBox.shrink(),
        ),
      );
    }
    for (final f in _checkFlags) {
      out.add(
        line(
          lead: Text(
            'Check',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: f.severity == Severity.high ? rad.critical : rad.review,
            ),
          ),
          note: f.message,
          action: TextButton(
            onPressed: () => setState(() {
              _seenChecks.add(f.message);
              _checkFlags = [
                for (final g in _checkFlags)
                  if (g.message != f.message) g,
              ];
            }),
            child: const Text('Seen'),
          ),
        ),
      );
    }
    for (final sentence in session.toReview) {
      final seen = TextButton(
        onPressed: () => session.markReviewed(sentence.number),
        child: const Text('Seen'),
      );
      if (sentence.flags.isEmpty) {
        out.add(
          line(
            lead: const SizedBox.shrink(),
            note: 'You edited this sentence: "${sentence.text}"',
            action: seen,
          ),
        );
        continue;
      }
      for (final f in sentence.flags) {
        final colour = f.importance == Importance.critical
            ? rad.critical
            : rad.review;
        final k = kept(f), o = other(f);
        final word = k.isEmpty ? o : k;
        final note = k.isEmpty
            ? 'may have been said, but was not typed'
            : o.isEmpty
            ? 'typed, but may not have been said'
            : 'could also be "$o"';
        out.add(
          line(
            lead: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                word,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: colour,
                ),
              ),
            ),
            note: note,
            action: seen,
          ),
        );
      }
    }
    return out;
  }
}

class _Silent implements SpeechEngine {
  @override
  String get name => 'none';
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) async => '';
}
