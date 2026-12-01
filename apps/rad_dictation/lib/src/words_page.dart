import 'package:material_ui/material_ui.dart';
import 'package:rad_core/rad_core.dart';

import 'services.dart';

/// The radiologist's own word list.
class WordsPage extends StatefulWidget {
  const WordsPage({super.key, required this.services});
  final AppServices services;

  @override
  State<WordsPage> createState() => _WordsPageState();
}

class _WordsPageState extends State<WordsPage> {
  final _input = TextEditingController();
  String? _error;

  void _add() {
    try {
      widget.services.words.add(_input.text);
      _input.clear();
      _error = null;
    } on PersonalWordError catch (e) {
      _error = e.message;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final terms = widget.services.words.terms;
    return Scaffold(
      appBar: AppBar(title: const Text('My words')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Words and phrases you use that the built-in vocabulary does not have. A word here is no longer flagged as '
              'unknown. It never hides a difference in a side, number, unit or negation.',
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('word-input'),
                    controller: _input,
                    decoration: InputDecoration(labelText: 'Word or phrase', errorText: _error, border: const OutlineInputBorder()),
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _add, child: const Text('Add')),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: terms.isEmpty
                  ? const Center(child: Text('No words yet.'))
                  : ListView(
                      children: [
                        for (final t in terms)
                          ListTile(
                            dense: true,
                            title: Text(t),
                            trailing: IconButton(
                              tooltip: 'Remove',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => setState(() => widget.services.words.remove(t)),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
