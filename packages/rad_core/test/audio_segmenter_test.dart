import 'dart:io';
import 'dart:typed_data';

import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  group('WAV', () {
    test('encode then decode gives the audio back', () {
      final a = audio([(200, true), (100, false)]);
      final b = decodeWav(encodeWav(a));
      expect(b.length, a.length);
      for (var i = 0; i < a.length; i += 97) {
        expect(b[i], closeTo(a[i], 1e-3));
      }
    });
    test('a file that is not a WAV is refused', () {
      expect(() => decodeWav(Uint8List(100)), throwsFormatException);
    });
    test('a WAV at the wrong sample rate is refused, not played at the wrong speed', () {
      final bytes = encodeWav(audio([(100, true)]));
      ByteData.sublistView(bytes).setUint32(24, 44100, Endian.little);
      expect(() => decodeWav(bytes), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('16000'))));
    });
    test('a file source delivers the whole recording in chunks', () async {
      final dir = Directory.systemTemp.createTempSync('rad_core_wav_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final a = audio([(450, true)]);
      final f = File('${dir.path}/t.wav')..writeAsBytesSync(encodeWav(a));
      final chunks = await WavFileSource(f, chunkMs: 100).chunks().toList();
      expect(chunks, hasLength(5));
      expect(chunks.fold<int>(0, (n, c) => n + c.length), a.length);
    });
  });

  group('segmenter', () {
    List<SegmentEvent> feed(Segmenter s, Float32List a) => [
          for (var i = 0; i < a.length; i += 1600) ...s.add(Float32List.sublistView(a, i, i + 1600 < a.length ? i + 1600 : a.length)),
        ];

    test('one sentence between pauses is found, with a little quiet kept at each end', () {
      final s = Segmenter();
      final events = feed(s, audio([(500, false), (1500, true), (1000, false)]));
      expect(events.map((e) => e.runtimeType), [SpeechStart, SpeechEnd]);
      final ms = (events.last as SpeechEnd).samples.length * 1000 ~/ sampleRate;
      expect(ms, inInclusiveRange(1600, 1900)); // 1500 of speech plus padding, not the whole second of silence
    });
    test('a short pause inside a sentence does not split it', () {
      final events = feed(Segmenter(pauseMs: 700), audio([(300, false), (800, true), (300, false), (800, true), (1000, false)]));
      expect(events.whereType<SpeechEnd>(), hasLength(1));
    });
    test('two sentences separated by a long pause are both found', () {
      final events = feed(Segmenter(), audio([(300, false), (800, true), (1000, false), (800, true), (1000, false)]));
      expect(events.whereType<SpeechStart>(), hasLength(2));
      expect(events.whereType<SpeechEnd>(), hasLength(2));
    });
    test('a click shorter than the minimum does not start a sentence', () {
      final events = feed(Segmenter(minSpeechMs: 250), audio([(500, false), (100, true), (1000, false)]));
      expect(events, isEmpty);
    });
    test('silence alone produces nothing', () {
      expect(feed(Segmenter(), audio([(3000, false)])), isEmpty);
    });
    test('audio that stops mid-sentence is returned by flush', () {
      final s = Segmenter();
      feed(s, audio([(300, false), (900, true)]));
      expect(s.inSpeech, isTrue);
      expect(s.flush(), isNotNull);
      expect(s.inSpeech, isFalse);
      expect(s.flush(), isNull);
    });
  });
}
