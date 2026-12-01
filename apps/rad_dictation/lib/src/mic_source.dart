import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:rad_core/rad_core.dart';
import 'package:record/record.dart';

/// Thrown when the microphone cannot be used.
class MicError implements Exception {
  MicError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The microphone as an [AudioSource]: 16 kHz, mono.
class MicSource implements AudioSource {
  /// [device] is the microphone to use; null means the system default.
  MicSource({this.device});

  final InputDevice? device;
  final AudioRecorder _recorder = AudioRecorder();
  final StreamController<Float32List> _out = StreamController<Float32List>();
  StreamSubscription<Uint8List>? _sub;
  var _stopped = false;

  /// Loudness of the last chunk, 0 to 1, for the level meter.
  final ValueNotifier<double> level = ValueNotifier(0);

  @override
  Stream<Float32List> chunks() {
    unawaited(_start());
    return _out.stream;
  }

  Future<void> _start() async {
    try {
      if (!await _recorder.hasPermission()) {
        throw MicError('The microphone is not available. Check that one is connected and that Windows allows this app to use it.');
      }
      final stream = await _recorder.startStream(
        RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: sampleRate, numChannels: 1, device: device),
      );
      if (_stopped) {
        await _recorder.stop();
        return;
      }
      int? carry; // a chunk can end in the middle of a 16-bit sample
      _sub = stream.listen(
        (bytes) {
          final data = carry == null ? bytes : Uint8List.fromList([carry!, ...bytes]);
          final n = data.length ~/ 2;
          carry = data.length.isOdd ? data.last : null;
          if (n == 0) return;
          final view = ByteData.sublistView(data);
          final samples = Float32List(n);
          var sum = 0.0;
          for (var i = 0; i < n; i++) {
            final v = view.getInt16(i * 2, Endian.little) / 32768.0;
            samples[i] = v;
            sum += v * v;
          }
          level.value = math.min(1, math.sqrt(sum / n) * 6);
          if (!_out.isClosed) _out.add(samples);
        },
        onError: (Object e) {
          if (!_out.isClosed) _out.addError(MicError('The microphone stopped: $e'));
          unawaited(stop());
        },
        onDone: () => unawaited(stop()),
      );
    } on Object catch (e) {
      if (!_out.isClosed) {
        _out.addError(e is MicError ? e : MicError('The microphone could not be started: $e'));
        await _out.close();
      }
    }
  }

  /// Stops recording. The audio stream then ends, and the controller
  /// finishes the last sentence.
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    try {
      await _recorder.stop();
    } on Object {
      // already stopped
    }
    await _sub?.cancel();
    level.value = 0;
    if (!_out.isClosed) await _out.close();
    await _recorder.dispose();
  }
}
