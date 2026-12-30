import 'dart:async';

import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  final oneSentence = audio([(300, false), (1500, true), (1200, false)]);
  final twoSentences = audio([(300, false), (1200, true), (2600, false), (1200, true), (2600, false)]);
  final onePausedSentence = audio([(300, false), (1200, true), (1000, false), (1200, true), (2600, false)]);

  test('draft text appears while speaking, then the sentence is heard and re-checked', () async {
    final live = FakeEngine('fast', (call, a) async => 'draft $call');
    final recheck = FakeEngine('strong', (call, a) async => 'final text');
    final updates = await TwoPassController(live: live, recheck: recheck).run(MemoryAudioSource(oneSentence)).toList();

    expect(updates.whereType<LiveText>(), isNotEmpty);
    final order = updates.map((u) => u.runtimeType).toList();
    expect(order.indexOf(LiveText), lessThan(order.indexOf(SentenceHeard)));
    expect(order.last, SentenceRechecked);
    expect(updates.whereType<SentenceRechecked>().single.rechecked, 'final text');
    expect(updates.every((u) => u.sentence == 1), isTrue);
  });

  test('the draft is read from a growing sentence, the re-check from the whole sentence', () async {
    final live = FakeEngine('fast', (call, a) async => 'x');
    final recheck = FakeEngine('strong', (call, a) async => 'x');
    await TwoPassController(live: live, recheck: recheck).run(MemoryAudioSource(oneSentence)).drain<void>();
    final drafts = live.lengthsMs.sublist(0, live.lengthsMs.length - 1);
    expect(drafts, orderedEquals([...drafts]..sort())); // each draft sees at least as much audio as the last
    expect(recheck.lengthsMs.single, greaterThanOrEqualTo(1500));
    expect(recheck.lengthsMs.single, live.lengthsMs.last); // same audio for both final passes
  });

  test('when the engines disagree the sentence is flagged with the differing words', () async {
    final live = FakeEngine('fast', (c, a) async => 'hypoechoic lesion in the left lobe');
    final recheck = FakeEngine('strong', (c, a) async => 'hyperechoic lesion in the left lobe');
    final r = (await TwoPassController(live: live, recheck: recheck).run(MemoryAudioSource(oneSentence)).toList()).whereType<SentenceRechecked>().single;
    expect(r.enginesDisagree, isTrue);
    expect(r.differences.single.live, 'hypoechoic');
    expect(r.differences.single.recheck, 'hyperechoic');
    expect(r.criticalWords, ['hyperechoic', 'left']);
  });

  test('when the engines agree nothing is flagged, but critical words are still listed', () async {
    final live = FakeEngine('fast', (c, a) async => 'Right renal calculus.');
    final recheck = FakeEngine('strong', (c, a) async => 'right renal calculus');
    final r = (await TwoPassController(live: live, recheck: recheck).run(MemoryAudioSource(oneSentence)).toList()).whereType<SentenceRechecked>().single;
    expect(r.enginesDisagree, isFalse);
    expect(r.criticalWords, ['right']);
  });

  test('a sentence the user edited is not overwritten by the re-check', () async {
    final gate = Completer<String>();
    final live = FakeEngine('fast', (c, a) async => 'heard text');
    final recheck = FakeEngine('strong', (c, a) => gate.future);
    final controller = TwoPassController(live: live, recheck: recheck);
    final updates = <DictationUpdate>[];
    final done = controller.run(MemoryAudioSource(oneSentence)).forEach((u) {
      updates.add(u);
      if (u is SentenceHeard) {
        controller.markEdited(u.sentence); // the user types into the sentence while the re-check is still running
        gate.complete('rechecked text');
      }
    });
    await done;
    final r = updates.whereType<SentenceRechecked>().single;
    expect(r.applied, isFalse);
    expect(r.rechecked, 'rechecked text'); // still offered as a suggestion
  });

  test('a draft that arrives after the sentence finished is dropped', () async {
    final slowDraft = Completer<String>();
    var call = 0;
    final live = FakeEngine('fast', (c, a) {
      call = c;
      return c == 1 ? slowDraft.future : Future.value('whole sentence');
    });
    final recheck = FakeEngine('strong', (c, a) async {
      slowDraft.complete('stale draft'); // the first draft only returns now, after the pause
      return 'whole sentence';
    });
    final updates = await TwoPassController(live: live, recheck: recheck).run(MemoryAudioSource(oneSentence)).toList();
    expect(call, greaterThanOrEqualTo(2));
    expect(updates.whereType<LiveText>(), isEmpty);
    expect(updates.whereType<SentenceHeard>().single.text, 'whole sentence');
  });

  test('drafts never queue up behind a slow engine', () async {
    final live = FakeEngine('fast', (c, a) async {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      return 'd';
    });
    final recheck = FakeEngine('strong', (c, a) async => 'd');
    // Audio arrives much faster than the engine answers.
    await TwoPassController(live: live, recheck: recheck, liveIntervalMs: 100).run(MemoryAudioSource(oneSentence, chunkMs: 100)).drain<void>();
    expect(live.lengthsMs.length, lessThan(6)); // 1500 ms / 100 ms would be 15 drafts if they queued
  });

  test('two sentences are numbered and each is re-checked', () async {
    final live = FakeEngine('fast', (c, a) async => 'h');
    final recheck = FakeEngine('strong', (c, a) async => 'r');
    final updates = await TwoPassController(live: live, recheck: recheck).run(MemoryAudioSource(twoSentences)).toList();
    expect(updates.whereType<SentenceHeard>().map((u) => u.sentence), [1, 2]);
    expect(updates.whereType<SentenceRechecked>().map((u) => u.sentence).toSet(), {1, 2});
  });

  group('short pauses inside a sentence', () {
    test('parts on either side of a short pause are one sentence, re-checked once over all the audio', () async {
      // Drafts are switched off here, so the fast engine is called once per finished part.
      final live = FakeEngine('fast', (c, a) async => 'part $c');
      final recheck = FakeEngine('strong', (c, a) async => 'whole sentence');
      final updates = await TwoPassController(live: live, recheck: recheck, liveIntervalMs: 100000).run(MemoryAudioSource(onePausedSentence)).toList();
      expect(live.lengthsMs, hasLength(2));
      expect(updates.map((u) => u.sentence).toSet(), {1});
      expect(recheck.lengthsMs, hasLength(1));
      expect(recheck.lengthsMs.single, greaterThanOrEqualTo(2400)); // both parts
      expect(updates.whereType<SentenceRechecked>().single.heard, 'part 1 part 2');
    });
    test('the heard text grows part by part', () async {
      final live = FakeEngine('fast', (c, a) async => 'part $c');
      final recheck = FakeEngine('strong', (c, a) async => 'r');
      final heard = (await TwoPassController(live: live, recheck: recheck, liveIntervalMs: 100000).run(MemoryAudioSource(onePausedSentence)).toList()).whereType<SentenceHeard>().map((u) => u.text).toList();
      expect(heard, ['part 1', 'part 1 part 2']);
    });
    test('a draft for the second part is shown after the first part, not instead of it', () async {
      // A finished part is about 1.5 s long (1.2 s of speech plus padding); drafts every 500 ms are shorter.
      final live = FakeEngine('fast', (c, a) async => a.length > 16000 * 1.25 ? 'first part' : 'dr');
      final recheck = FakeEngine('strong', (c, a) async => 'r');
      final drafts = (await TwoPassController(live: live, recheck: recheck, liveIntervalMs: 500).run(MemoryAudioSource(onePausedSentence)).toList()).whereType<LiveText>().map((u) => u.text).toList();
      expect(drafts, contains('first part dr'));
    });
    test('a very long sentence is closed at a short pause once it passes the limit', () async {
      final live = FakeEngine('fast', (c, a) async => 'p');
      final recheck = FakeEngine('strong', (c, a) async => 'r');
      final long = audio([(300, false), (1500, true), (1000, false), (1500, true), (1000, false), (1500, true), (2600, false)]);
      final updates = await TwoPassController(live: live, recheck: recheck, maxSentenceMs: 3000).run(MemoryAudioSource(long)).toList();
      expect(updates.whereType<SentenceRechecked>().length, 2);
    });
  });

  group('noise', () {
    test('a part that is only a hesitation sound is dropped and never re-checked', () async {
      final live = FakeEngine('fast', (c, a) async => 'Um');
      final recheck = FakeEngine('strong', (c, a) async => 'Oh');
      final updates = await TwoPassController(live: live, recheck: recheck).run(MemoryAudioSource(oneSentence)).toList();
      expect(updates.whereType<SentenceHeard>(), isEmpty);
      expect(updates.whereType<SentenceRechecked>(), isEmpty);
      expect(recheck.lengthsMs, isEmpty);
    });
    test('a noise part inside a sentence is left out of the re-check audio and the heard text', () async {
      final live = FakeEngine('fast', (c, a) async => c == 1 ? 'Mm-hmm.' : 'liver is normal');
      final recheck = FakeEngine('strong', (c, a) async => 'liver is normal');
      final updates = await TwoPassController(live: live, recheck: recheck, liveIntervalMs: 100000).run(MemoryAudioSource(onePausedSentence)).toList();
      expect(updates.whereType<SentenceRechecked>().single.heard, 'liver is normal');
      expect(recheck.lengthsMs.single, lessThan(2000)); // only the second part's audio
    });
  });

  test('a failed re-check is reported and the heard text stands', () async {
    final live = FakeEngine('fast', (c, a) async => 'heard text');
    final recheck = FakeEngine('strong', (c, a) async => throw StateError('model crashed'));
    final updates = await TwoPassController(live: live, recheck: recheck).run(MemoryAudioSource(oneSentence)).toList();
    expect(updates.whereType<SentenceHeard>().single.text, 'heard text');
    expect(updates.whereType<SentenceRechecked>(), isEmpty);
    expect(updates.whereType<EngineFailed>().single.stage, 'recheck');
  });

  test('a failed fast engine is reported and the stream still ends', () async {
    final live = FakeEngine('fast', (c, a) async => throw StateError('no model'));
    final recheck = FakeEngine('strong', (c, a) async => 'r');
    final updates = await TwoPassController(live: live, recheck: recheck).run(MemoryAudioSource(oneSentence)).toList();
    expect(updates.whereType<EngineFailed>().map((e) => e.stage), contains('heard'));
    expect(updates.whereType<SentenceRechecked>(), isEmpty);
  });

  test('audio that ends mid-sentence is still heard and re-checked', () async {
    final live = FakeEngine('fast', (c, a) async => 'h');
    final recheck = FakeEngine('strong', (c, a) async => 'r');
    final updates = await TwoPassController(live: live, recheck: recheck).run(MemoryAudioSource(audio([(300, false), (900, true)]))).toList();
    expect(updates.whereType<SentenceRechecked>(), hasLength(1));
  });

  test('silence produces no updates', () async {
    final live = FakeEngine('fast', (c, a) async => 'h');
    final recheck = FakeEngine('strong', (c, a) async => 'r');
    expect(await TwoPassController(live: live, recheck: recheck).run(MemoryAudioSource(audio([(2500, false)]))).toList(), isEmpty);
    expect(live.lengthsMs, isEmpty);
  });

  test('the vocabulary prompt reaches both engines', () async {
    final live = FakeEngine('fast', (c, a) async => 'h');
    final recheck = FakeEngine('strong', (c, a) async => 'r');
    await TwoPassController(live: live, recheck: recheck, prompt: 'USG abdomen').run(MemoryAudioSource(oneSentence)).drain<void>();
    expect(live.prompts.toSet(), {'USG abdomen'});
    expect(recheck.prompts.toSet(), {'USG abdomen'});
  });

  group('side remarks', () {
    final lex = SetLexicon(medical: {'liver', 'lesion', 'fracture'}, ordinary: {'thank', 'you', 'please', 'no', 'is', 'the', 'seen'}, phrases: const {});
    test('a short sentence with no medical word is a likely side remark', () {
      expect(isLikelyAside('Thank you please.', lex), isTrue);
    });
    test('short dictation is not', () {
      expect(isLikelyAside('No fracture.', lex), isFalse);
      expect(isLikelyAside('Impression:', lex), isFalse);
      expect(isLikelyAside('Normal study.', lex), isFalse);
      expect(isLikelyAside('8 mm', lex), isFalse);
    });
    test('a longer sentence is never marked', () {
      expect(isLikelyAside('thank you please you is the seen', lex), isFalse);
    });
  });

  group('second-opinion engine', () {
    test('the re-check is compared with the second opinion, read part by part as each part ends', () async {
      final live = FakeEngine('live', (call, a) async => 'live text');
      final recheck = FakeEngine('strong', (call, a) async => 'final text');
      final check = FakeEngine('check', (call, a) async => 'other text');
      final r = (await TwoPassController(live: live, recheck: recheck, check: check).run(MemoryAudioSource(oneSentence)).toList())
          .whereType<SentenceRechecked>()
          .single;
      expect(r.heard, 'other text');
      expect(r.rechecked, 'final text');
      expect(check.lengthsMs.single, recheck.lengthsMs.single); // one part: the same audio, once
    });
    test('a sentence spoken in two parts gets the second opinion of both parts, joined', () async {
      final live = FakeEngine('live', (call, a) async => 'live');
      final recheck = FakeEngine('strong', (call, a) async => 'final text');
      final check = FakeEngine('check', (call, a) async => 'part $call');
      final r = (await TwoPassController(live: live, recheck: recheck, check: check, liveIntervalMs: 100000).run(MemoryAudioSource(onePausedSentence)).toList())
          .whereType<SentenceRechecked>()
          .single;
      expect(r.heard, 'part 1 part 2');
    });
    test('if the second opinion fails, the live text stands in, the sentence still finishes, and the failure is reported', () async {
      final live = FakeEngine('live', (call, a) async => 'live text');
      final recheck = FakeEngine('strong', (call, a) async => 'final text');
      final check = FakeEngine('check', (call, a) async => throw StateError('broken'));
      final updates = await TwoPassController(live: live, recheck: recheck, check: check).run(MemoryAudioSource(oneSentence)).toList();
      expect(updates.whereType<SentenceRechecked>().single.heard, 'live text');
      expect(updates.whereType<EngineFailed>().single.stage, 'check');
    });
    test('one engine can do both the live text and the re-check', () async {
      final medasr = FakeEngine('medasr', (call, a) async => 'final text');
      final check = FakeEngine('check', (call, a) async => 'final text');
      final r = (await TwoPassController(live: medasr, recheck: medasr, check: check).run(MemoryAudioSource(oneSentence)).toList())
          .whereType<SentenceRechecked>()
          .single;
      expect(r.text, 'final text');
      expect(r.needsReview, isFalse);
    });
  });
}
