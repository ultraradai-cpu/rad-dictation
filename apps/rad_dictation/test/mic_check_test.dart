import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rad_dictation/src/mic_check.dart';
import 'package:rad_dictation/src/services.dart';
import 'package:record/record.dart' show InputDevice;

Float32List noise(double level, {int seconds = 2}) {
  final r = math.Random(3);
  return Float32List.fromList([
    for (var i = 0; i < 16000 * seconds; i++)
      (r.nextDouble() * 2 - 1) * level * math.sqrt(3),
  ]);
}

// Bursts of tone with gaps, like words. [level] is the loudness of the bursts.
Float32List voice(double level, {int seconds = 6, bool clip = false}) =>
    Float32List.fromList([
      for (var i = 0; i < 16000 * seconds; i++)
        (i ~/ 8000).isEven
            ? (level *
                      math.sqrt2 *
                      math.sin(2 * math.pi * 200 * i / 16000) *
                      (clip ? 3 : 1))
                  .clamp(-1.0, 1.0)
                  .toDouble()
            : 0.0,
    ]);

void main() {
  test('a normal voice in a quiet room is fine', () {
    final r = checkMic(silence: noise(0.001), speech: voice(0.1));
    expect(r.problems, isEmpty);
    expect(r.speechAboveNoiseDb, greaterThan(30));
  });
  test('no sound at all', () {
    final r = checkMic(silence: Float32List(32000), speech: Float32List(96000));
    expect(r.problems.single, contains('No sound arrived'));
  });
  test('a voice too quiet to be told from silence', () {
    final r = checkMic(silence: noise(0.0005), speech: voice(0.008));
    expect(r.problems.single, contains('too quiet'));
  });
  test('a voice on the quiet side', () {
    final r = checkMic(silence: noise(0.0005), speech: voice(0.02));
    expect(r.problems.single, contains('quiet side'));
  });
  test('distortion from too much gain', () {
    final r = checkMic(silence: noise(0.001), speech: voice(0.5, clip: true));
    expect(r.problems.any((p) => p.contains('distorting')), isTrue);
  });
  test('room noise loud enough to be taken for speech', () {
    final r = checkMic(silence: noise(0.02), speech: voice(0.2));
    expect(r.problems.single, contains('room noise alone'));
  });
  test('a voice only a little above the noise', () {
    final r = checkMic(silence: noise(0.008), speech: voice(0.035));
    expect(r.problems.single, contains('not much louder'));
  });
  test('the chosen microphone is remembered, and a damaged settings file falls back to the default', () {
    final dir = Directory.systemTemp.createTempSync('settings');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/settings.json');
    expect(AppSettings(file).microphone, isNull);
    AppSettings(file).microphone = const InputDevice(
      id: 'usb-1',
      label: 'USB mic',
    );
    expect(AppSettings(file).microphone!.id, 'usb-1');
    expect(AppSettings(file).microphone!.label, 'USB mic');
    AppSettings(file).microphone = null;
    expect(AppSettings(file).microphone, isNull);
    file.writeAsStringSync('{broken');
    expect(AppSettings(file).microphone, isNull);
  });
}
