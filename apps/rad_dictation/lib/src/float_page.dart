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
    unawaited(widget.host.enter(_layout, expanded: _showChecks));
  }

  TwoPassController _controller(SpeechEngine fast, SpeechEngine recheck) => TwoPassController(live: fast, recheck: recheck, lexicon: s.lexicon);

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
    // Nothing left to check: close the list again.
    if (_expanded && session.toReview.isEmpty && untyped.isEmpty) unawaited(_setExpanded(false));
    setState(() {});
  }

  Future<void> _setExpanded(bool value) async {
    if (_expanded == value) return;
    setState(() => _expanded = value);
    await widget.host.enter(_layout, expanded: _showChecks);
  }

  Future<void> _setLayout(FloatLayout layout) async {
    s.settings.floatLayout = layout;
    setState(() => _layout = layout);
    await widget.host.enter(layout, expanded: _showChecks);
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

  @override
  Widget build(BuildContext context) {
    final rad = context.rad;
    final vertical = _layout == FloatLayout.side;
    final count = session.toReview.length + (untyped.isEmpty ? 0 : 1);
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
              child: Text('$count to check', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1A1206))),
            ),
          );
    final menu = PopupMenuButton<Object>(
      tooltip: 'Layout and close',
      onSelected: (v) => v is FloatLayout ? unawaited(_setLayout(v)) : unawaited(_close()),
      itemBuilder: (context) => [
        for (final l in FloatLayout.values) CheckedPopupMenuItem<Object>(value: l, checked: l == _layout, child: Text(l.label)),
        const PopupMenuDivider(),
        const PopupMenuItem<Object>(value: 'close', child: Text('Back to the full window')),
      ],
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(_status, maxLines: vertical ? 3 : 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _error != null ? rad.critical : null)),
        if (_layout != FloatLayout.pill || _showChecks)
          Text(
            session.liveText.isEmpty ? 'A sentence is typed about a second after you pause.' : session.liveText,
            key: const Key('float-live'),
            maxLines: vertical ? 3 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: rad.muted, fontStyle: session.liveText.isEmpty ? null : FontStyle.italic),
          ),
      ],
    );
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
        child: Row(children: [mic, const SizedBox(width: 12), level, const SizedBox(width: 12), Expanded(child: words), const SizedBox(width: 8), badge, menu]),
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
    return ListView(
      children: [
        if (untyped.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: rad.card, border: Border.all(color: rad.critical), borderRadius: BorderRadius.circular(10)),
            child: Row(
              children: [
                Expanded(child: Text('Could not type into the other program. ${untyped.length} sentence(s) are kept here.', style: const TextStyle(fontSize: 13))),
                FilledButton(key: const Key('float-copy'), onPressed: _copyUntyped, child: const Text('Copy')),
              ],
            ),
          ),
        for (final sentence in review)
          for (final f in sentence.flags)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
              decoration: BoxDecoration(
                color: rad.card,
                border: Border.all(color: f.importance == Importance.critical ? rad.critical : rad.review),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (f.chosen == Chosen.rechecked ? f.rechecked : f.heard).isEmpty ? 'Nothing written' : (f.chosen == Chosen.rechecked ? f.rechecked : f.heard),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                        Text('Other engine: "${f.chosen == Chosen.rechecked ? f.heard : f.rechecked}". Already typed; fix it in the other program if wrong.', style: small),
                      ],
                    ),
                  ),
                  if (f == sentence.flags.last) TextButton(onPressed: () => session.markReviewed(sentence.number), child: const Text('Seen')),
                ],
              ),
            ),
      ],
    );
  }
}

class _Silent implements SpeechEngine {
  @override
  String get name => 'none';
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) async => '';
}
