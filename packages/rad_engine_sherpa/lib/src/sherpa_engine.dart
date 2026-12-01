import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:rad_core/rad_core.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'medasr_text.dart';
import 'sherpa_model.dart';

/// Thrown when a model cannot be loaded or a transcription fails.
class SherpaEngineError implements Exception {
  SherpaEngineError(this.message);
  final String message;
  @override
  String toString() => 'SherpaEngineError: $message';
}

/// A speech engine that runs a sherpa-onnx model on this computer.
///
/// The model lives in its own isolate, so reading audio never freezes the
/// screen, and the fast engine and the re-check engine can work at the same
/// time. Requests are answered in the order they were made.
class SherpaSpeechEngine implements SpeechEngine {
  SherpaSpeechEngine._(this.name, this._isolate, this._requests, this._replies) {
    _replies.listen((message) {
      final (id, text, error) = message as (int, String?, String?);
      final waiting = _waiting.remove(id);
      if (waiting == null) return;
      error == null ? waiting.complete(text!) : waiting.completeError(SherpaEngineError(error));
    });
  }

  /// Loads [model] and returns once it is ready. [threads] is how many
  /// processor threads the model may use.
  static Future<SherpaSpeechEngine> start(SherpaModel model, {int threads = 2, String? name}) async {
    final missing = model.missingFiles;
    if (missing.isNotEmpty) throw SherpaEngineError('Model files are missing: ${missing.join(', ')}');
    final replies = ReceivePort();
    final stream = replies.asBroadcastStream();
    final isolate = await Isolate.spawn(_serve, (replies.sendPort, model.kind, model.files, threads), errorsAreFatal: true);
    final first = await stream.first;
    if (first is! SendPort) {
      replies.close();
      isolate.kill();
      throw SherpaEngineError('The model could not be loaded: $first');
    }
    return SherpaSpeechEngine._(name ?? model.kind.name, isolate, first, stream);
  }

  @override
  final String name;
  final Isolate _isolate;
  final SendPort _requests;
  final Stream<dynamic> _replies;
  final Map<int, Completer<String>> _waiting = {};
  var _next = 0;
  var _closed = false;

  /// The model takes no vocabulary hint, so [prompt] is not used.
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) {
    if (_closed) return Future.error(SherpaEngineError('The engine is closed.'));
    final id = _next++;
    final done = Completer<String>();
    _waiting[id] = done;
    _requests.send((id, TransferableTypedData.fromList([samples])));
    return done.future;
  }

  /// Unloads the model. Requests still waiting fail.
  void close() {
    if (_closed) return;
    _closed = true;
    _isolate.kill(priority: Isolate.immediate);
    for (final w in _waiting.values) {
      w.completeError(SherpaEngineError('The engine was closed.'));
    }
    _waiting.clear();
  }
}

// MedASR is fed at most this much audio at a time.
const _medAsrChunk = 25 * sampleRate;

void _serve((SendPort, SherpaModelKind, Map<String, String>, int) start) {
  final (replyTo, kind, files, threads) = start;
  final sherpa.OfflineRecognizer recognizer;
  try {
    sherpa.initBindings();
    final model = switch (kind) {
      SherpaModelKind.parakeetTdt => sherpa.OfflineModelConfig(
          transducer: sherpa.OfflineTransducerModelConfig(
            encoder: files['encoder']!,
            decoder: files['decoder']!,
            joiner: files['joiner']!,
          ),
          tokens: files['tokens']!,
          modelType: 'nemo_transducer',
          numThreads: threads,
          debug: false,
        ),
      SherpaModelKind.medAsrCtc => sherpa.OfflineModelConfig(
          medasr: sherpa.OfflineMedAsrCtcModelConfig(model: files['model']!),
          tokens: files['tokens']!,
          numThreads: threads,
          debug: false,
        ),
    };
    recognizer = sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(model: model));
  } on Object catch (e) {
    replyTo.send('$e');
    return;
  }

  String read(Float32List samples) {
    final stream = recognizer.createStream();
    try {
      stream.acceptWaveform(samples: samples, sampleRate: sampleRate);
      recognizer.decode(stream);
      return recognizer.getResult(stream).text;
    } finally {
      stream.free();
    }
  }

  final requests = ReceivePort();
  replyTo.send(requests.sendPort);
  requests.listen((message) {
    final (id, data) = message as (int, TransferableTypedData);
    try {
      final samples = data.materialize().asFloat32List();
      final String text;
      if (samples.isEmpty) {
        text = '';
      } else if (kind == SherpaModelKind.medAsrCtc) {
        final parts = [
          for (var i = 0; i < samples.length; i += _medAsrChunk)
            read(Float32List.sublistView(samples, i, i + _medAsrChunk < samples.length ? i + _medAsrChunk : samples.length)),
        ];
        text = cleanMedAsrText(parts.join(' '));
      } else {
        text = read(samples).trim();
      }
      replyTo.send((id, text, null));
    } on Object catch (e) {
      replyTo.send((id, null, '$e'));
    }
  });
}
