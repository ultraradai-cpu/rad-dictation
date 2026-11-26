/// Audio as the core sees it: mono, 16 kHz, floats in -1..1, arriving in
/// small chunks. A microphone and a recorded file look the same from here,
/// which is what lets the controller be tested without a microphone.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// The only sample rate the core works in.
const sampleRate = 16000;

abstract interface class AudioSource {
  /// Chunks of audio in order. The stream ends when the source is finished.
  Stream<Float32List> chunks();
}

/// Plays audio that is already in memory, in fixed-size chunks.
class MemoryAudioSource implements AudioSource {
  MemoryAudioSource(this.samples, {this.chunkMs = 100, this.realTime = false});

  final Float32List samples;
  final int chunkMs;

  /// When true, chunks are delivered at the speed a microphone would.
  final bool realTime;

  @override
  Stream<Float32List> chunks() async* {
    final step = sampleRate * chunkMs ~/ 1000;
    for (var i = 0; i < samples.length; i += step) {
      final end = i + step < samples.length ? i + step : samples.length;
      if (realTime) await Future<void>.delayed(Duration(milliseconds: chunkMs));
      yield Float32List.sublistView(samples, i, end);
    }
  }
}

/// Plays a 16 kHz, mono, 16-bit WAV file as if it were a microphone.
class WavFileSource implements AudioSource {
  WavFileSource(this.file, {this.chunkMs = 100, this.realTime = false});

  final File file;
  final int chunkMs;
  final bool realTime;

  @override
  Stream<Float32List> chunks() =>
      MemoryAudioSource(decodeWav(file.readAsBytesSync()), chunkMs: chunkMs, realTime: realTime).chunks();
}

/// Reads a 16 kHz mono 16-bit PCM WAV. Anything else is refused with a clear
/// message rather than played at the wrong speed.
Float32List decodeWav(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  String tag(int at) => String.fromCharCodes(bytes.sublist(at, at + 4));
  if (bytes.length < 44 || tag(0) != 'RIFF' || tag(8) != 'WAVE') {
    throw const FormatException('Not a WAV file.');
  }
  int? channels, rate, bits, format;
  var at = 12;
  while (at + 8 <= bytes.length) {
    final id = tag(at);
    final size = data.getUint32(at + 4, Endian.little);
    final body = at + 8;
    if (id == 'fmt ') {
      format = data.getUint16(body, Endian.little);
      channels = data.getUint16(body + 2, Endian.little);
      rate = data.getUint32(body + 4, Endian.little);
      bits = data.getUint16(body + 14, Endian.little);
    } else if (id == 'data') {
      if (format != 1 || bits != 16) throw const FormatException('WAV must be 16-bit PCM.');
      if (channels != 1) throw FormatException('WAV must be mono, found $channels channels.');
      if (rate != sampleRate) throw FormatException('WAV must be $sampleRate Hz, found $rate Hz.');
      final available = bytes.length - body;
      final count = (size < available ? size : available) ~/ 2;
      final out = Float32List(count);
      for (var i = 0; i < count; i++) {
        out[i] = data.getInt16(body + i * 2, Endian.little) / 32768.0;
      }
      return out;
    }
    at = body + size + (size.isOdd ? 1 : 0);
  }
  throw const FormatException('WAV has no audio data.');
}

/// Writes samples as a 16 kHz mono 16-bit WAV.
Uint8List encodeWav(Float32List samples) {
  final bytes = Uint8List(44 + samples.length * 2);
  final data = ByteData.sublistView(bytes);
  void tag(int at, String s) => bytes.setRange(at, at + 4, s.codeUnits);
  tag(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    data.setInt16(44 + i * 2, v, Endian.little);
  }
  return bytes;
}
