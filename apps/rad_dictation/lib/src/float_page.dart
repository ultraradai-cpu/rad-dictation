import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rad_core/rad_core.dart';

import 'float_host.dart';
import 'mic_source.dart';
import 'services.dart';
import 'theme.dart';

/// Floating mode: a small window that stays on top of another program (a
/// PACS, a RIS, Word) and types each re-checked sentence where the cursor is.
///
/// A sentence is typed only after the re-check, because text already typed
/// into another program cannot be corrected from here. Everything dictated
/// is also kept in an encrypted report on this computer as a backup.
class FloatPage extends StatefulWidget {
  const FloatPage({super.key, required this.services, required this.host, this.audioSource});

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
  MicSource? _mic;
  var _recording = false;
  var _finishing = false;
  var _loading = false;
  String? _error;

  final Set<int> _typed = {};
  Future<void> _typing = Future.value();

  /// Sentences that could not be typed into the other program.
  final List<String> untyped = [];

  AppServices get s => widget.services;

  @override
  void initState() {
    super.initState();
    _layout = s.settings.floatLayout;
    report = s.store.create(s.newReportId());
    session = DictationSession(report: report, controller: _controller(_Silent(), _Silent()), corrections: s.corrections)..onChange = _changed;
    unawaited(_place());
  }

  TwoPassController _controller(SpeechEngine fast, SpeechEngine recheck) => TwoPassController(live: fast, recheck: recheck, lexicon: s.lexicon);

  // How tall the list of words to check is: a line of instruction, then a
  // card per sentence with a line per word.
  double get _listHeight {
    final cards = [
      if (untyped.isNotEmpty) 64.0,
      for (final sentence in session.toReview) 28.0 + 26.0 * (sentence.flags.isEmpty ? 2 : sentence.flags.length),
    ];
    if (cards.isEmpty) return 70;
    final across = _layout == FloatLayout.strip;
    final body = across ? cards.reduce((a, b) => a > b ? a : b) : cards.reduce((a, b) => a + b) + 8.0 * (cards.length - 1);
    return 34 + body + 12;
  }

  var _placedHeight = -1.0;
  Future<void> _place() {
    _placedHeight = _listHeight;
    return widget.host.enter(_layout, expanded: _showChecks, listHeight: _placedHeight);
  }

  // The side panel always has room for the checks; the others open on demand.
  bool get _showChecks => _layout == FloatLayout.side || _expanded;

  @override
  void dispose() {
    session.onChange = null;
    unawaited(_mic?.stop());
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    for (final sentence in session.sentences) {
      if (!sentence.rechecked || sentence.aside || _typed.contains(sentence.number) || sentence.text.isEmpty) continue;
      _typed.add(sentence.number);
      final text = '${sentence.text} ';
      // One sentence at a time, in order.
      _typing = _typing.then((_) async {
        final ok = await widget.host.type(text);
        if (!ok && mounted) setState(() => untyped.add(text.trim()));
      });
    }
    // The list grew or shrank: fit the window to it.
    if (_showChecks && _listHeight != _placedHeight) unawaited(_place());
    // Nothing left to check: close the list again.
    if (_expanded && session.toReview.isEmpty && untyped.isEmpty) unawaited(_setExpanded(false));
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
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = s.models.allInstalled ? 'The speech models could not be loaded: $e' : 'Install the speech models in the full window first.';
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
    } on Object catch (e) {
      _error = '$e';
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
    await Clipboard.setData(ClipboardData(text: untyped.join(' ')));
    setState(untyped.clear);
  }

  String get _status {
    if (_error != null) return _error!;
    if (_loading) return 'Loading the speech models...';
    if (_finishing) return 'Finishing the last sentence...';
    if (!_recording) return 'Click into the other program, then press the microphone.';
    final title = widget.host.targetTitle;
    return title == null ? 'Listening' : 'Typing into: $title';
  }

  // The pill has room for a word or two only.
  String get _shortStatus {
    if (_error != null) return 'Problem';
    if (_loading) return 'Loading...';
    if (_finishing) return 'Finishing...';
    return _recording ? 'Listening' : 'Ready';
  }

  int get _doubts => session.toReview.fold(0, (n, s) => n + (s.flags.isEmpty ? 1 : s.flags.length));

  @override
  Widget build(BuildContext context) {
    final rad = context.rad;
    final vertical = _layout == FloatLayout.side;
    final count = _doubts + (untyped.isEmpty ? 0 : 1);
    final compact = _layout == FloatLayout.pill && !_showChecks;
    final mic = SizedBox(
      width: 52,
      height: 52,
      child: _recording
          ? FilledButton(
              key: const Key('float-stop'),
              style: FilledButton.styleFrom(backgroundColor: rad.stop, foregroundColor: Colors.white, shape: const CircleBorder(), padding: EdgeInsets.zero),
              onPressed: _stop,
              child: const Icon(Icons.stop, semanticLabel: 'Stop dictation'),
            )
          : FilledButton(
              key: const Key('float-dictate'),
              style: FilledButton.styleFrom(shape: const CircleBorder(), padding: EdgeInsets.zero),
              onPressed: _finishing || _loading ? null : _start,
              child: const Icon(Icons.mic, semanticLabel: 'Dictate'),
            ),
    );
    final badge = count == 0
        ? const SizedBox.shrink()
        : InkWell(
            key: const Key('float-count'),
            onTap: vertical ? null : () => _setExpanded(!_expanded),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: rad.review, borderRadius: BorderRadius.circular(12)),
              child: Text('$count to check',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1A1206) : Colors.white)),
            ),
          );
    final menu = PopupMenuButton<Object>(
      tooltip: 'Layout and close',
      onSelected: (v) {
        if (v is FloatLayout) {
          unawaited(_setLayout(v));
        } else if (v == 'edge') {
          final p = s.settings.floatPlacement;
          s.settings.floatPlacement = _layout == FloatLayout.side ? p.withEdges(sideOnLeft: !p.sideOnLeft) : p.withEdges(stripOnTop: !p.stripOnTop);
          unawaited(_place());
        } else {
          unawaited(_close());
        }
      },
      itemBuilder: (context) => [
        for (final l in FloatLayout.values) CheckedPopupMenuItem<Object>(value: l, checked: l == _layout, child: Text(l.label)),
        const PopupMenuDivider(),
        if (_layout == FloatLayout.side)
          PopupMenuItem<Object>(value: 'edge', child: Text(s.settings.floatPlacement.sideOnLeft ? 'Move to the right edge' : 'Move to the left edge')),
        if (_layout == FloatLayout.strip)
          PopupMenuItem<Object>(value: 'edge', child: Text(s.settings.floatPlacement.stripOnTop ? 'Move to the bottom' : 'Move to the top')),
        const PopupMenuItem<Object>(value: 'close', child: Text('Back to the full window')),
      ],
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: _status,
          child: Text(compact ? _shortStatus : _status,
              maxLines: vertical ? 3 : 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _error != null ? rad.critical : null)),
        ),
        if (!compact)
          Text(
            session.liveText.isEmpty ? 'A sentence is typed about a second after you pause.' : session.liveText,
            key: const Key('float-live'),
            maxLines: vertical ? 3 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: rad.muted, fontStyle: session.liveText.isEmpty ? null : FontStyle.italic),
          ),
      ],
    );
    // A grip to drag the window by. The side panel and the strip are fixed to an edge instead.
    final grip = _layout == FloatLayout.pill || _layout == FloatLayout.bar
        ? Tooltip(
            message: 'Drag to move',
            child: widget.host.dragArea(
              child: SizedBox(
                key: const Key('float-grip'),
                width: 22,
                height: 52,
                child: Icon(Icons.drag_indicator, size: 20, color: rad.muted),
              ),
            ),
          )
        : const SizedBox.shrink();
    final level = _recording && _mic != null
        ? SizedBox(width: 40, child: ValueListenableBuilder<double>(valueListenable: _mic!.level, builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 6)))
        : const SizedBox.shrink();

    final Widget body;
    if (vertical) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [mic, const SizedBox(width: 12), level, const Spacer(), badge, menu]),
          const SizedBox(height: 10),
          words,
          const Divider(height: 24),
          Expanded(child: _checks()),
        ],
      );
    } else {
      final bar = SizedBox(
        height: 52,
        child: Row(children: [grip, mic, const SizedBox(width: 12), level, const SizedBox(width: 12), Expanded(child: words), const SizedBox(width: 8), badge, menu]),
      );
      body = _showChecks ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: _checks()), const Divider(height: 16), bar]) : bar;
    }
    return Scaffold(
      backgroundColor: rad.bar,
      body: Container(
        decoration: BoxDecoration(border: Border.all(color: rad.line)),
        padding: const EdgeInsets.all(10),
        child: body,
      ),
    );
  }

  Widget _checks() {
    final rad = context.rad;
    final review = session.toReview;
    final small = TextStyle(fontSize: 12, color: rad.muted);
    if (review.isEmpty && untyped.isEmpty) return Center(child: Text('Nothing to check.', style: small));
    final across = _layout == FloatLayout.strip; // the strip is wide and low: cards go side by side
    final cards = [
      if (untyped.isNotEmpty)
        Container(
          width: across ? 380 : null,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: rad.card, border: Border.all(color: rad.critical), borderRadius: BorderRadius.circular(10)),
          child: Row(
            children: [
              Expanded(child: Text('Could not type into the other program. ${untyped.length} sentence(s) are kept here.', style: const TextStyle(fontSize: 13))),
              FilledButton(key: const Key('float-copy'), onPressed: _copyUntyped, child: const Text('Copy')),
            ],
          ),
        ),
      for (final sentence in review) _doubtCard(sentence, width: across ? 380 : null),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Already typed. If a word is wrong, correct it in the other program.', style: small),
        const SizedBox(height: 8),
        Expanded(
          child: across
              ? ListView.separated(scrollDirection: Axis.horizontal, itemCount: cards.length, separatorBuilder: (_, _) => const SizedBox(width: 8), itemBuilder: (_, i) => Align(alignment: Alignment.topLeft, child: cards[i]))
              : ListView.separated(itemCount: cards.length, separatorBuilder: (_, _) => const SizedBox(height: 8), itemBuilder: (_, i) => cards[i]),
        ),
      ],
    );
  }

  Widget _doubtCard(SessionSentence sentence, {double? width}) {
    final rad = context.rad;
    String kept(MergeDecision f) => f.chosen == Chosen.rechecked ? f.rechecked : f.heard;
    String other(MergeDecision f) => f.chosen == Chosen.rechecked ? f.heard : f.rechecked;
    return Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: rad.card,
        border: Border.all(color: sentence.hasCritical ? rad.critical : rad.review),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (sentence.flags.isEmpty) Text(sentence.suggestion ?? sentence.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                for (final f in sentence.flags)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(
                          text: kept(f).isEmpty ? 'left out' : kept(f),
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: f.importance == Importance.critical ? rad.critical : rad.review),
                        ),
                        TextSpan(
                          text: other(f).isEmpty ? '   the other engine heard nothing here' : '   the other engine heard "${other(f)}"',
                          style: TextStyle(fontSize: 12, color: rad.muted),
                        ),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
          TextButton(onPressed: () => session.markReviewed(sentence.number), child: const Text('Seen')),
        ],
      ),
    );
  }
}

class _Silent implements SpeechEngine {
  @override
  String get name => 'none';
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) async => '';
}
