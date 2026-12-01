import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:rad_checks/rad_checks.dart';
import 'package:rad_core/rad_core.dart';

import 'mic_source.dart';
import 'services.dart';

const _sectionNames = {
  Section.clinicalDetails: 'Clinical details',
  Section.technique: 'Technique',
  Section.findings: 'Findings',
  Section.impression: 'Impression',
};

/// The text the report checks read: findings, then the impression under its heading.
String textForChecks(Report report) {
  final findings = report.text(Section.findings).trim(), impression = report.text(Section.impression).trim();
  return impression.isEmpty ? findings : '$findings\nImpression: $impression';
}

/// One report: dictate, type, review flags, check, sign and export.
class ReportPage extends StatefulWidget {
  const ReportPage({super.key, required this.services, required this.reportId, this.create = false, this.audioSource});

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
  final Map<Section, TextEditingController> _text = {for (final s in Section.values) s: TextEditingController()};
  final Map<Section, FocusNode> _focus = {for (final s in Section.values) s: FocusNode()};
  var _applying = false;
  String? _loadNote;

  MicSource? _mic;
  var _recording = false;
  var _finishing = false;
  var _loadingModels = false;
  String? _error;

  List<CheckFlag>? _checks;
  String? _sex;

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
    session = DictationSession(report: report, controller: _newController(_NoEngine(), _NoEngine()))..onChange = _onSessionChange;
    _syncFromReport();
  }

  TwoPassController _newController(SpeechEngine fast, SpeechEngine recheck) =>
      TwoPassController(live: fast, recheck: recheck, lexicon: s.lexicon);

  @override
  void dispose() {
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

  void _onSessionChange() {
    if (!mounted) return;
    _syncFromReport();
    setState(() {});
  }

  // Makes the text boxes show the report. Called after voice or undo changes.
  void _syncFromReport() {
    _applying = true;
    for (final section in Section.values) {
      final c = _text[section]!, now = report.text(section);
      if (c.text == now) continue;
      final at = c.selection.isValid ? c.selection.baseOffset.clamp(0, now.length) : now.length;
      c.value = TextEditingValue(text: now, selection: TextSelection.collapsed(offset: at));
    }
    _applying = false;
  }

  // The user typed. Turn the change into one report edit.
  void _typed(Section section, String now) {
    if (_applying) return;
    final old = report.text(section);
    if (old == now) return;
    var start = 0;
    while (start < old.length && start < now.length && old.codeUnitAt(start) == now.codeUnitAt(start)) {
      start++;
    }
    var oldEnd = old.length, nowEnd = now.length;
    while (oldEnd > start && nowEnd > start && old.codeUnitAt(oldEnd - 1) == now.codeUnitAt(nowEnd - 1)) {
      oldEnd--;
      nowEnd--;
    }
    try {
      session.userEdit(section, start, oldEnd - start, now.substring(start, nowEnd));
      _checks = null;
    } on ReportError catch (e) {
      _error = e.message;
      _syncFromReport();
    }
    setState(() {});
  }

  Future<void> _startRecording() async {
    setState(() {
      _error = null;
      _loadingModels = true;
    });
    final Engines engines;
    try {
      engines = await s.engines();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingModels = false;
        _error = s.models.allInstalled ? 'The speech models could not be loaded: $e' : 'The speech models are not installed. Go back and open "Speech models".';
      });
      return;
    }
    if (!mounted) return;
    session.startRecording(_newController(engines.fast, engines.recheck));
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
    } on Object catch (e) {
      _error = '$e';
    }
    await _mic?.stop();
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

  void _runChecks() {
    setState(() => _checks = checkReport(textForChecks(report), sex: _sex, vocabulary: s.checkVocabulary));
  }

  Future<void> _sign() async {
    final checks = checkReport(textForChecks(report), sex: _sex, vocabulary: s.checkVocabulary);
    setState(() => _checks = checks);
    final serious = checks.where((c) => c.severity != Severity.note).length;
    final pending = session.toReview.length;
    final name = TextEditingController();
    final signer = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign report'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (pending > 0) Text('$pending dictated sentence(s) still have differences you have not marked as looked at.', style: const TextStyle(color: Colors.red)),
              if (serious > 0) Text('The report checks raised $serious point(s). They are listed on the right.', style: const TextStyle(color: Colors.red)),
              if (pending == 0 && serious == 0) const Text('No open differences and no check points.'),
              const SizedBox(height: 8),
              const Text('The checks are an aid. They miss errors and you remain responsible for the report.'),
              const SizedBox(height: 12),
              TextField(key: const Key('signer'), controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Signed by', border: OutlineInputBorder())),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, name.text.trim()), child: Text(pending + serious > 0 ? 'Sign anyway' : 'Sign')),
        ],
      ),
    );
    if (signer == null || !mounted) return;
    _guard(() => report.sign(signer));
  }

  Future<void> _reopen() async {
    final reason = TextEditingController();
    final why = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reopen signed report'),
        content: TextField(controller: reason, autofocus: true, decoration: const InputDecoration(labelText: 'Reason', border: OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, reason.text.trim()), child: const Text('Reopen')),
        ],
      ),
    );
    if (why == null || !mounted) return;
    _guard(() => report.reopen(why));
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: exportPlainText(report)));
    _say('Report copied. Paste it into your RIS, PACS or Word.');
  }

  Future<void> _saveRtf() async {
    try {
      final dir = await s.exportDirectory();
      final file = File(p.join(dir.path, '${report.id}.rtf'));
      await file.writeAsString(exportRtf(report), flush: true);
      _say('Saved for Word: ${file.path}');
    } on Object catch (e) {
      _say('Could not save: $e');
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _showSentence(SessionSentence sentence) {
    final at = sentence.offset;
    if (at == null) return;
    final c = _text[sentence.section]!;
    final end = (at + sentence.length).clamp(0, c.text.length);
    _focus[sentence.section]!.requestFocus();
    c.selection = TextSelection(baseOffset: at.clamp(0, end), extentOffset: end);
  }

  @override
  Widget build(BuildContext context) {
    final signed = report.isSigned;
    final busy = _recording || _finishing || _loadingModels;
    return Scaffold(
      appBar: AppBar(
        title: Text(signed ? 'Report (signed by ${report.signedBy})' : 'Report'),
        actions: [
          IconButton(tooltip: 'Undo', onPressed: report.canUndo && !busy ? () => _guard(session.undo) : null, icon: const Icon(Icons.undo)),
          IconButton(tooltip: 'Redo', onPressed: report.canRedo && !busy ? () => _guard(session.redo) : null, icon: const Icon(Icons.redo)),
          PopupMenuButton<ReportTemplate>(
            tooltip: 'Insert a template',
            enabled: !signed && !busy,
            icon: const Icon(Icons.article_outlined),
            onSelected: (t) => _guard(() => applyTemplate(report, t)),
            itemBuilder: (context) => [
              for (final t in s.templates) PopupMenuItem(value: t, child: Text('${t.modality}: ${t.name}')),
            ],
          ),
          TextButton.icon(onPressed: busy ? null : _runChecks, icon: const Icon(Icons.fact_check_outlined), label: const Text('Check')),
          TextButton.icon(onPressed: _copy, icon: const Icon(Icons.copy), label: const Text('Copy')),
          TextButton.icon(onPressed: _saveRtf, icon: const Icon(Icons.save_alt), label: const Text('Save for Word')),
          if (signed)
            TextButton.icon(onPressed: _reopen, icon: const Icon(Icons.lock_open), label: const Text('Reopen'))
          else
            FilledButton.icon(key: const Key('sign'), onPressed: busy ? null : _sign, icon: const Icon(Icons.draw_outlined), label: const Text('Sign')),
          const SizedBox(width: 12),
        ],
      ),
      body: Column(
        children: [
          if (_loadNote != null) _Notice(_loadNote!, onClose: () => setState(() => _loadNote = null)),
          if (_error != null) _Notice(_error!, error: true, onClose: () => setState(() => _error = null)),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 3, child: _editor(signed)),
                const VerticalDivider(width: 1),
                SizedBox(width: 380, child: _sidePanel()),
              ],
            ),
          ),
          _dictationBar(signed),
        ],
      ),
    );
  }

  Widget _editor(bool signed) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final section in Section.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                key: Key('section-${section.name}'),
                controller: _text[section],
                focusNode: _focus[section],
                readOnly: signed,
                minLines: section == Section.findings ? 8 : (section == Section.impression ? 3 : 1),
                maxLines: null,
                onChanged: (v) => _typed(section, v),
                onTap: () {
                  if (session.target != section) setState(() => session.target = section);
                },
                decoration: InputDecoration(
                  labelText: _sectionNames[section],
                  alignLabelWithHint: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: session.target == section ? const Tooltip(message: 'Dictation goes here', child: Icon(Icons.mic, size: 18)) : null,
                ),
              ),
            ),
        ],
      );

  Widget _dictationBar(bool signed) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            if (_recording)
              FilledButton.icon(
                key: const Key('stop'),
                style: FilledButton.styleFrom(backgroundColor: scheme.error),
                onPressed: _stopRecording,
                icon: const Icon(Icons.stop),
                label: const Text('Stop'),
              )
            else
              FilledButton.icon(
                key: const Key('dictate'),
                onPressed: signed || _finishing || _loadingModels ? null : _startRecording,
                icon: const Icon(Icons.mic),
                label: const Text('Dictate'),
              ),
            const SizedBox(width: 12),
            SegmentedButton<Section>(
              showSelectedIcon: false,
              segments: [for (final sec in Section.values) ButtonSegment(value: sec, label: Text(_sectionNames[sec]!))],
              selected: {session.target},
              onSelectionChanged: (v) => setState(() => session.target = v.first),
            ),
            const SizedBox(width: 12),
            if (_recording && _mic != null)
              SizedBox(
                width: 60,
                child: ValueListenableBuilder<double>(valueListenable: _mic!.level, builder: (_, v, _) => LinearProgressIndicator(value: v)),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _loadingModels
                    ? 'Loading the speech models...'
                    : _finishing
                        ? 'Finishing the last sentence...'
                        : _recording
                            ? (session.liveText.isEmpty ? 'Listening...' : session.liveText)
                            : '',
                key: const Key('live-text'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontStyle: FontStyle.italic, color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sidePanel() {
    final review = session.toReview, asides = session.asides;
    final unknown = report.isSigned
        ? const <String>[]
        : unknownWords('${report.text(Section.findings)} ${report.text(Section.impression)}', s.lexicon).take(12).toList();
    final theme = Theme.of(context);
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
          child: Text(text, style: theme.textTheme.titleSmall),
        );
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        heading(review.isEmpty ? 'To look at: nothing' : 'To look at: ${review.length}'),
        if (review.isEmpty && session.sentences.isEmpty)
          Text('Where the two speech engines disagree about a sentence, it is listed here.', style: theme.textTheme.bodySmall),
        for (final sentence in review) _reviewCard(sentence),
        if (session.failures.isNotEmpty) ...[
          heading('Engine problems: ${session.failures.length}'),
          Text('A speech engine failed on ${session.failures.length} occasion(s). The text already shown was kept, but those sentences were not re-checked.',
              style: theme.textTheme.bodySmall),
        ],
        if (asides.isNotEmpty) ...[
          heading('Side remarks kept out: ${asides.length}'),
          for (final a in asides)
            Card(
              child: ListTile(
                dense: true,
                title: Text(a.text),
                trailing: TextButton(onPressed: () => _guard(() => session.restoreAside(a.number)), child: const Text('Put back')),
              ),
            ),
        ],
        if (unknown.isNotEmpty) ...[
          heading('Words not in the vocabulary'),
          Text('If a word is spelt correctly, add it so it is not flagged again.', style: theme.textTheme.bodySmall),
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
        ],
        heading('Report checks'),
        Row(
          children: [
            const Text('Patient sex: '),
            DropdownButton<String?>(
              value: _sex,
              items: const [
                DropdownMenuItem(value: null, child: Text('not given')),
                DropdownMenuItem(value: 'male', child: Text('male')),
                DropdownMenuItem(value: 'female', child: Text('female')),
              ],
              onChanged: (v) => setState(() {
                _sex = v;
                _checks = null;
              }),
            ),
          ],
        ),
        if (_checks == null)
          Text('Press "Check" to compare the impression with the findings: side, present or absent, measurements, sex.', style: theme.textTheme.bodySmall)
        else if (_checks!.isEmpty)
          const Text('The checks found nothing. They do not catch every error.')
        else
          for (final c in _checks!) _checkCard(c),
      ],
    );
  }

  Widget _reviewCard(SessionSentence sentence) {
    final theme = Theme.of(context);
    final critical = sentence.hasCritical;
    return Card(
      key: Key('review-${sentence.number}'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: critical ? theme.colorScheme.error : theme.colorScheme.outlineVariant, width: critical ? 2 : 1),
      ),
      child: InkWell(
        onTap: () => _showSentence(sentence),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(sentence.text, maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
              const SizedBox(height: 6),
              for (final f in sentence.flags)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text.rich(
                    TextSpan(children: [
                      if (f.importance == Importance.critical) TextSpan(text: 'CHECK  ', style: TextStyle(color: theme.colorScheme.error, fontWeight: FontWeight.bold)),
                      TextSpan(text: '"${f.chosen == Chosen.rechecked ? f.rechecked : f.heard}"', style: const TextStyle(fontWeight: FontWeight.bold)),
                      TextSpan(text: '  (other engine: "${f.chosen == Chosen.rechecked ? f.heard : f.rechecked}")'),
                    ]),
                  ),
                ),
              if (sentence.suggestion != null)
                Text('You edited this sentence, so the re-check was not applied. It read: "${sentence.suggestion}"', style: theme.textTheme.bodySmall),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: () => session.markReviewed(sentence.number), child: const Text('Looked at')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _checkCard(CheckFlag c) {
    final theme = Theme.of(context);
    final colour = switch (c.severity) {
      Severity.high => theme.colorScheme.error,
      Severity.medium => Colors.orange.shade800,
      Severity.note => theme.colorScheme.outline,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(c.message, style: TextStyle(color: colour, fontWeight: FontWeight.w600)),
            for (final e in c.evidence) Padding(padding: const EdgeInsets.only(top: 4), child: Text(e, style: theme.textTheme.bodySmall)),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text, {this.error = false, required this.onClose});
  final String text;
  final bool error;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: error ? scheme.errorContainer : scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            Expanded(child: SelectableText(text)),
            IconButton(onPressed: onClose, icon: const Icon(Icons.close, size: 18)),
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
