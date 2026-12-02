import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services.dart';
import 'theme.dart';
import 'ui.dart';

/// Shown instead of the app when it cannot open the reports: still loading,
/// already open, or the key is missing. Says what happened and what to do.
class StartProblemPage extends StatefulWidget {
  const StartProblemPage({
    super.key,
    required this.error,
    required this.onRetry,
    this.keyStore,
  });
  final Object? error;
  final VoidCallback onRetry;

  /// Where an entered recovery key is stored. Replaced in tests.
  final KeyStore? keyStore;

  @override
  State<StartProblemPage> createState() => _StartProblemPageState();
}

class _StartProblemPageState extends State<StartProblemPage> {
  final _code = TextEditingController();
  String? _codeError;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    try {
      final key = keyFromRecoveryCode(_code.text);
      await (widget.keyStore ?? SecureKeyStore()).write(key);
      widget.onRetry();
    } on FormatException catch (e) {
      setState(() => _codeError = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.error;
    if (e == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final Widget body;
    if (e is AlreadyRunning) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Contrast Vaani is already open',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          const PageIntro(
            'Use the window that is already open (it may be the small floating window). Two copies writing the same reports '
            'could damage them, so this copy will not open them.',
          ),
          const SizedBox(height: 20),
          OutlinedButton(
            onPressed: widget.onRetry,
            child: const Text('Try again'),
          ),
        ],
      );
    } else if (e is KeyMissing) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Your reports are locked',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          PageIntro(
            e.wrongKey
                ? 'The reports on this computer were saved with a different key. This happens after signing in to another Windows '
                      'account. Sign in to the account that created them, or enter the recovery key below.'
                : 'The key that opens your reports is missing. This happens after Windows is reset or the reports are copied to a '
                      'new computer. Enter the recovery key you saved from Contrast Vaani.',
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: 640,
            child: TextField(
              key: const Key('recovery-input'),
              controller: _code,
              decoration: InputDecoration(
                labelText: 'Recovery key',
                hintText: 'XXXX-XXXX-XXXX-...',
                errorText: _codeError,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => _unlock(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('recovery-unlock'),
            onPressed: _unlock,
            child: const Text('Unlock reports'),
          ),
          const SizedBox(height: 16),
          const Muted(
            'Nothing has been changed or deleted. Without the recovery key the reports cannot be opened by anyone.',
          ),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Contrast Vaani could not start',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          const PageIntro(
            'Your reports have not been changed. Restart the computer and try again; if this keeps happening, '
            'send the details below to support.',
          ),
          Details('$e'),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: widget.onRetry,
            child: const Text('Try again'),
          ),
        ],
      );
    }
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(40),
        child: Align(alignment: Alignment.topLeft, child: body),
      ),
    );
  }
}

/// Shows the recovery key so it can be written down, printed or kept in a safe place.
class RecoveryKeyPage extends StatefulWidget {
  const RecoveryKeyPage({super.key, required this.services});
  final AppServices services;

  @override
  State<RecoveryKeyPage> createState() => _RecoveryKeyPageState();
}

class _RecoveryKeyPageState extends State<RecoveryKeyPage> {
  String? _code;
  late final _name = TextEditingController(
    text: widget.services.settings.signerName ?? '',
  );
  final _pin = TextEditingController(), _pin2 = TextEditingController();
  String? _pinMessage;
  var _pinError = false;

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    _pin2.dispose();
    super.dispose();
  }

  void _savePin() {
    final settings = widget.services.settings;
    setState(() {
      if (_pin.text != _pin2.text) {
        _pinError = true;
        _pinMessage = 'The two PINs are not the same.';
        return;
      }
      try {
        settings.setPin(_pin.text);
        _pinError = false;
        _pinMessage = _pin.text.isEmpty
            ? 'PIN removed. Signing needs no PIN.'
            : 'PIN saved. Signing and reopening now ask for it.';
        _pin.clear();
        _pin2.clear();
      } on FormatException catch (e) {
        _pinError = true;
        _pinMessage = e.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final rad = context.rad;
    return RadPage(
      title: const Text('Signing and recovery'),
      maxWidth: 820,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading('Signing', top: 0),
          const PageIntro(
            'Reports are signed with this name. With a PIN, nobody else at this computer can sign or reopen a '
            'report in your name. The PIN does not protect against someone who can change the app\'s files.',
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              SizedBox(
                width: 360,
                child: TextField(
                  key: const Key('signer-name'),
                  controller: _name,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Your name as it appears on reports',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                key: const Key('save-name'),
                onPressed: () {
                  widget.services.settings.signerName = _name.text;
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('Name saved.')));
                },
                child: const Text('Save name'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              SizedBox(
                width: 170,
                child: TextField(
                  key: const Key('pin'),
                  controller: _pin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: widget.services.settings.hasPin
                        ? 'New PIN'
                        : 'PIN (4 to 8 digits)',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 170,
                child: TextField(
                  key: const Key('pin2'),
                  controller: _pin2,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'PIN again',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                key: const Key('save-pin'),
                onPressed: _savePin,
                child: Text(
                  widget.services.settings.hasPin ? 'Change PIN' : 'Set PIN',
                ),
              ),
              if (widget.services.settings.hasPin) ...[
                const SizedBox(width: 6),
                TextButton(
                  onPressed: () {
                    _pin.clear();
                    _pin2.clear();
                    _savePin();
                  },
                  child: const Text('Remove PIN'),
                ),
              ],
            ],
          ),
          if (_pinMessage != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _pinMessage!,
                style: TextStyle(
                  fontSize: 13.5,
                  color: _pinError ? rad.critical : rad.ok,
                ),
              ),
            ),
          const SectionHeading('Recovery key'),
          const PageIntro(
            'Your reports are encrypted with a key kept by Windows for this account. If Windows is reset, or you move '
            'to a new computer, the reports can only be opened again with this recovery key. Write it down or print it, and keep '
            'it somewhere safe, away from this computer. Anyone with the key and a copy of the reports can read them.',
          ),
          const SizedBox(height: 20),
          if (_code == null)
            FilledButton(
              key: const Key('show-recovery'),
              onPressed: () async {
                final code = await widget.services.recoveryKey();
                widget.services.settings.recoverySeen = true;
                setState(() => _code = code);
              },
              child: const Text('Show recovery key'),
            )
          else ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                border: Border.all(color: rad.line),
                borderRadius: BorderRadius.circular(6),
              ),
              child: SelectableText(
                _code!,
                key: const Key('recovery-code'),
                style: const TextStyle(
                  fontSize: 18,
                  height: 1.6,
                  fontFamily: 'Consolas',
                  fontFamilyFallback: ['Liberation Mono', 'monospace'],
                ),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: _code!)),
              child: const Text('Copy'),
            ),
          ],
          const SectionHeading('Where the reports are'),
          SelectableText(
            widget.services.dataDirectory.path,
            style: TextStyle(fontSize: 13.5, color: rad.muted),
          ),
        ],
      ),
    );
  }
}
