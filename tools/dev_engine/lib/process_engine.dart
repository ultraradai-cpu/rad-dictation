/// Development-only [SpeechEngine] that sends audio to `engine_server.py`.
///
/// It exists so the two-pass controller can be run against real speech models
/// and recorded audio before the app's own engine is written. Requests are
/// answered one at a time, in order, as a single local model would.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:rad_core/rad_core.dart';

class ProcessSpeechEngine implements SpeechEngine {
  ProcessSpeechEngine._(this.name, this._process, this._tmp);

  @override
  final String name;
  final Process _process;
  final Directory _tmp;
  final Map<int, Completer<String>> _waiting = {};
  final List<double> computeSeconds = [];
  var _next = 0;

  static Future<ProcessSpeechEngine> start(String name, {required String python, required String server, required List<String> args}) async {
    final process = await Process.start(python, [server, ...args]);
    final tmp = Directory.systemTemp.createTempSync('dev_engine_');
    final engine = ProcessSpeechEngine._(name, process, tmp);
    final ready = Completer<void>();
    unawaited(process.stderr.drain<void>());
    process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
      final Map<String, Object?> msg;
      try {
        msg = jsonDecode(line) as Map<String, Object?>;
      } on FormatException {
        return; // model libraries sometimes print their own lines
      }
      if (msg['ready'] == true) {
        ready.complete();
        return;
      }
      final waiter = engine._waiting.remove(msg['id']);
      if (waiter == null) return;
      if (msg['error'] != null) {
        waiter.completeError(StateError('$name: ${msg['error']}'));
      } else {
        engine.computeSeconds.add((msg['seconds']! as num).toDouble());
        waiter.complete(msg['text']! as String);
      }
    }, onDone: () {
      if (!ready.isCompleted) ready.completeError(StateError('$name: engine process exited before it was ready.'));
      for (final w in engine._waiting.values) {
        w.completeError(StateError('$name: engine process exited.'));
      }
    });
    await ready.future;
    return engine;
  }

  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) {
    final id = ++_next;
    final file = File('${_tmp.path}/$id.wav')..writeAsBytesSync(encodeWav(samples));
    final done = Completer<String>();
    _waiting[id] = done;
    _process.stdin.writeln(jsonEncode({'id': id, 'path': file.path, if (prompt != null) 'prompt': prompt}));
    return done.future.whenComplete(() {
      if (file.existsSync()) file.deleteSync();
    });
  }

  Future<void> close() async {
    await _process.stdin.close();
    _process.kill();
    if (_tmp.existsSync()) _tmp.deleteSync(recursive: true);
  }
}
