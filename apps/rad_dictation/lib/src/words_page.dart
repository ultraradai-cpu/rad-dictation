import 'package:material_ui/material_ui.dart';
import 'package:rad_core/rad_core.dart';

import 'services.dart';
import 'theme.dart';
import 'ui.dart';

enum _Tab { words, corrections, macros }

/// The radiologist's own words, the corrections the app makes by itself, and macros.
class WordsPage extends StatefulWidget {
  const WordsPage({super.key, required this.services, this.startOnMacros = false});
  final AppServices services;

  /// Open on the Macros tab (from the report screen's Macro menu).
  final bool startOnMacros;

  @override
  State<WordsPage> createState() => _WordsPageState();
}

class _WordsPageState extends State<WordsPage> {
  late var _tab = widget.startOnMacros ? _Tab.macros : _Tab.words;
  final _word = TextEditingController();
  final _from = TextEditingController();
  final _to = TextEditingController();
  final _macroName = TextEditingController();
  final _macroText = TextEditingController();
  String? _error;

  AppServices get s => widget.services;

  @override
  void dispose() {
    _word.dispose();
    _from.dispose();
    _to.dispose();
    _macroName.dispose();
    _macroText.dispose();
    super.dispose();
  }

  void _addWord() {
    try {
      s.words.add(_word.text);
      _word.clear();
      _error = null;
    } on PersonalWordError catch (e) {
      _error = e.message;
    }
    setState(() {});
  }

  void _addCorrection() {
    try {
      s.corrections.add(_from.text, _to.text);
      _from.clear();
      _to.clear();
      _error = null;
    } on CorrectionError catch (e) {
      _error = e.message;
    }
    setState(() {});
  }

  void _saveMacro() {
    try {
      s.macros.add(_macroName.text, _macroText.text);
      _macroName.clear();
      _macroText.clear();
      _error = null;
    } on MacroError catch (e) {
      _error = e.message;
    }
    setState(() {});
  }

  /// One macro per starter template: "normal" and the study, with its findings.
  void _addStarters() {
    for (final t in s.templates) {
      final findings = t.text[Section.findings];
      if (findings == null || findings.trim().isEmpty) continue;
      final study = t.name.replaceAll(RegExp(r',?\s*normal\s*$', caseSensitive: false), '');
      final name = 'normal ${macroName(study)}';
      if (Macros.whyNot(name, findings) == null && !s.macros.all.any((m) => m.name == macroName(name))) {
        s.macros.add(name, findings);
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final words = s.words.terms, corrections = s.corrections.all, macros = s.macros.all;
    return RadPage(
      title: const Text('My words'),
      maxWidth: 880,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<_Tab>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: _Tab.words, label: Text('Words  ${words.length}')),
              ButtonSegment(value: _Tab.corrections, label: Text('Corrections  ${corrections.length}')),
              ButtonSegment(value: _Tab.macros, label: Text('Macros  ${macros.length}')),
            ],
            selected: {_tab},
            onSelectionChanged: (v) => setState(() {
              _tab = v.first;
              _error = null;
            }),
          ),
          const SizedBox(height: 18),
          ...switch (_tab) {
            _Tab.words => _words(words),
            _Tab.corrections => _corrections(corrections),
            _Tab.macros => _macros(macros),
          },
        ],
      ),
    );
  }

  Widget _field(TextEditingController c, String label, VoidCallback submit, {Key? key, double width = 300}) => SizedBox(
        width: width,
        child: TextField(
          key: key,
          controller: c,
          onSubmitted: (_) => submit(),
          decoration: InputDecoration(isDense: true, labelText: label, border: OutlineInputBorder(borderRadius: BorderRadius.circular(6))),
        ),
      );

  Widget _remove(VoidCallback onPressed) => Align(alignment: Alignment.centerRight, child: TextButton(onPressed: onPressed, child: const Text('Remove')));

  List<Widget> _words(List<String> words) => [
        const PageIntro('Words and phrases you use that the built-in vocabulary does not have. A word here is no longer '
            'marked as unknown. It never hides a difference in a side, number, unit or negation.'),
        const SizedBox(height: 16),
        Row(children: [
          _field(_word, 'Word or phrase', _addWord, key: const Key('word-input')),
          const SizedBox(width: 10),
          OutlinedButton(onPressed: _addWord, child: const Text('Add')),
        ]),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(fontSize: 13.5, color: context.rad.critical))),
        const SizedBox(height: 20),
        const TableLine(header: true, flex: [5, -120], cells: [Text('WORD'), SizedBox.shrink()]),
        if (words.isEmpty) const Padding(padding: EdgeInsets.fromLTRB(12, 16, 12, 0), child: Muted('No words yet. Unknown words in a report can be added from the report screen.')),
        for (final w in words)
          TableLine(minHeight: 46, flex: const [5, -120], cells: [
            Text(w, style: const TextStyle(fontSize: 14.5)),
            _remove(() => setState(() => s.words.remove(w))),
          ]),
      ];

  List<Widget> _corrections(List<Correction> list) => [
        const PageIntro('When the speech engines write the word on the left, the app writes the one on the right. '
            'Sides, numbers, units, negations and look-alike words are never corrected automatically.'),
        const SizedBox(height: 16),
        Row(children: [
          _field(_from, 'Engines write', _addCorrection, width: 240),
          const SizedBox(width: 10),
          Muted('becomes', size: 14),
          const SizedBox(width: 10),
          _field(_to, 'Written as', _addCorrection, width: 240),
          const SizedBox(width: 10),
          OutlinedButton(onPressed: _addCorrection, child: const Text('Add')),
        ]),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(fontSize: 13.5, color: context.rad.critical))),
        const SizedBox(height: 20),
        const TableLine(header: true, flex: [4, 4, -120], cells: [Text('ENGINES WRITE'), Text('WRITTEN AS'), SizedBox.shrink()]),
        if (list.isEmpty)
          const Padding(padding: EdgeInsets.fromLTRB(12, 16, 12, 0), child: Muted('None yet. When you correct a word in a report, the app offers to remember it.')),
        for (final c in list)
          TableLine(minHeight: 46, flex: const [4, 4, -120], cells: [
            Muted(c.from, size: 14.5),
            Text(c.to, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
            _remove(() => setState(() => s.corrections.remove(c.from))),
          ]),
      ];

  List<Widget> _macros(List<Macro> list) => [
        const PageIntro('Say "macro" and the name, for example "macro normal liver", as a sentence on its own. The text is '
            'put where you are dictating, exactly as written here. A side in the name must be heard exactly: '
            '"macro normal left kidney" never inserts the right kidney.'),
        const SizedBox(height: 16),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _field(_macroName, 'Name, e.g. normal liver', _saveMacro, key: const Key('macro-name'), width: 240),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: const Key('macro-text'),
              controller: _macroText,
              minLines: 2,
              maxLines: 6,
              decoration: InputDecoration(isDense: true, labelText: 'Text to insert', border: OutlineInputBorder(borderRadius: BorderRadius.circular(6))),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton(key: const Key('macro-save'), onPressed: _saveMacro, child: const Text('Save')),
        ]),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(fontSize: 13.5, color: context.rad.critical))),
        const SizedBox(height: 20),
        const TableLine(header: true, flex: [3, 7, -150], cells: [Text('SAY "MACRO" AND'), Text('INSERTS'), SizedBox.shrink()]),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
            child: Row(children: [
              const Expanded(child: Muted('No macros yet. You can start from the findings of the normal templates, then edit them.')),
              TextButton(key: const Key('macro-starters'), onPressed: _addStarters, child: const Text('Add from normal templates')),
            ]),
          ),
        for (final m in list)
          TableLine(minHeight: 52, flex: const [3, 7, -150], cells: [
            Text(m.name, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
            Text(m.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5)),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(
                onPressed: () => setState(() {
                  _macroName.text = m.name;
                  _macroText.text = m.text;
                }),
                child: const Text('Edit'),
              ),
              TextButton(onPressed: () => setState(() => s.macros.remove(m.name)), child: const Text('Remove')),
            ]),
          ]),
        const SizedBox(height: 28),
        const SectionHeading('Spoken punctuation'),
        const SizedBox(height: 6),
        const Muted('Say "full stop", "comma", "colon", "semicolon", "question mark", "query" (puts ? before the next words), '
            '"open bracket" and "close bracket", "next line" or "new paragraph". "Colon" and "period" are only taken as '
            'punctuation when the speech engine marks them as a command, so "sigmoid colon" stays a word.', size: 13.5),
      ];
}
