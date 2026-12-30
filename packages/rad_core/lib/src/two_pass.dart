/// The two-pass dictation controller.
///
/// While the radiologist speaks, the live engine re-reads the sentence so far
/// and the text appears as a draft. At each pause, the re-check engine reads
/// the whole sentence, and its text is merged with a second engine's text.
/// Where the two disagree on something that matters, the sentence is flagged.
/// In the app the live and re-check engines are both MedASR and the second
/// opinion is Parakeet ([check]); without [check], the live text is used.
///
/// A short pause does not end a sentence. The speaker's words between short
/// pauses are "parts"; parts are joined into one sentence until a longer
/// pause, and the re-check reads the whole sentence at once. That gives the
/// stronger engine more context and stops a mid-sentence hesitation from
/// cutting the sentence up. A part that is only noise or a hesitation sound
/// is dropped.
///
/// Optionally a third engine, [TwoPassController.check], also reads the whole
/// sentence at the pause. Its text, not the live engine's, is then what the
/// re-check is compared with. This lets the most accurate engine do the live
/// text and the final text, while a different engine gives the second
/// opinion that flags doubtful words.
///
/// Rules the controller keeps:
/// - A sentence the user has edited is never overwritten by the re-check.
/// - A late draft never replaces a finished sentence.
/// - If an engine fails, the text already shown stays, and the failure is
///   reported instead of hidden.
library;

import 'dart:async';
import 'dart:typed_data';

import 'audio.dart';
import 'lexicon.dart';
import 'merge.dart';
import 'segmenter.dart';
import 'speech_engine.dart';
import 'text_compare.dart';

sealed class DictationUpdate {
  DictationUpdate(this.sentence);

  /// Which sentence this is about, counting from 1.
  final int sentence;
}

/// Draft text for the sentence still being spoken. Replaces the earlier draft.
class LiveText extends DictationUpdate {
  LiveText(super.sentence, this.text);
  final String text;
}

/// The speaker paused. This is the fast engine's text for the sentence so far.
/// It can arrive more than once for a sentence, each time longer, as further
/// parts are spoken after short pauses.
class SentenceHeard extends DictationUpdate {
  SentenceHeard(super.sentence, this.text);
  final String text;
}

/// The stronger engine has re-checked the sentence.
const _reportWords = {'findings', 'finding', 'impression', 'impressions', 'technique', 'history', 'indication', 'comparison', 'normal', 'study', 'advised', 'correlation'};

/// Whether [text] looks like a remark to someone in the room rather than
/// dictation: at most four words, none medical, no number, no report word.
bool isLikelyAside(String text, Lexicon lexicon) {
  final words = [
    for (final w in text.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
      if (w.isNotEmpty) w
  ];
  if (words.isEmpty || words.length > 4) return false;
  return !words.any((w) => lexicon.isMedical(w) || _reportWords.contains(w) || RegExp(r'\d').hasMatch(w));
}

class SentenceRechecked extends DictationUpdate {
  SentenceRechecked(
    super.sentence, {
    required this.heard,
    required this.rechecked,
    required this.applied,
    required this.differences,
    required this.criticalWords,
    this.merged,
    this.likelyAside = false,
  });

  /// True when the sentence is a few words with no medical or report word in
  /// it ("Thank you please"), so it was probably said to someone in the room.
  /// The app should show it apart from the report and let the user put it
  /// back with one action. Nothing is deleted. Always false without a lexicon.
  final bool likelyAside;

  /// The text the re-check was compared with: the second-opinion engine's
  /// when the controller has one, otherwise the live engine's.
  final String heard;

  /// The stronger engine's text.
  final String rechecked;

  /// False when the user had already edited this sentence. The app must then
  /// keep the user's text and may offer [rechecked] as a suggestion.
  final bool applied;

  /// Where the two engines wrote different words. Empty means they agree.
  final List<Difference> differences;

  /// Words in [rechecked] that must be highlighted whatever the engines say.
  final List<String> criticalWords;

  /// The two texts merged word by word, with a decision for each difference.
  /// Null when the controller was given no lexicon; the app then shows
  /// [rechecked] and treats every difference as needing a look.
  final MergedSentence? merged;

  /// The text to show: the merge when there is one, otherwise the re-check.
  String get text => merged?.text ?? rechecked;

  bool get enginesDisagree => differences.isNotEmpty;

  /// True when the radiologist should look at this sentence: a flagged merge
  /// decision, or, without a lexicon, any disagreement at all.
  bool get needsReview => merged?.needsReview ?? enginesDisagree;
}

/// An engine failed. The text already shown for the sentence stands.
class EngineFailed extends DictationUpdate {
  EngineFailed(super.sentence, {required this.stage, required this.error});

  /// `live`, `heard`, `recheck`, or `check` (the second opinion; the sentence
  /// was still finished, but its doubtful words may not be marked).
  final String stage;
  final Object error;
}

class TwoPassController {
  TwoPassController({
    required this.live,
    required this.recheck,
    Segmenter? segmenter,
    this.liveIntervalMs = 300,
    this.sentencePauseMs = 1800,
    this.maxSentenceMs = 25000,
    this.prompt,
    this.lexicon,
    this.check,
  }) : _segmenter = segmenter ?? Segmenter();

  /// Fast engine for draft text.
  final SpeechEngine live;

  /// Stronger engine for the background re-check.
  final SpeechEngine recheck;

  /// How much new audio must arrive before the draft is refreshed.
  final int liveIntervalMs;

  /// Silence that ends a sentence. Shorter pauses only end a part of it.
  final int sentencePauseMs;

  /// A sentence longer than this is closed at the next short pause, so the
  /// re-check never has to read more than the engine handles in one go.
  final int maxSentenceMs;

  /// Optional second opinion read over the whole sentence at the pause. When
  /// set, the re-check is merged with this engine's text; when null, with the
  /// live engine's text. If it fails, the live engine's text is used instead.
  final SpeechEngine? check;

  /// Vocabulary hint passed to the engines.
  final String? prompt;

  /// Word lists used to merge the two engines' text. Without it, the re-check
  /// text is shown as it is and every difference counts as a flag.
  final Lexicon? lexicon;

  final Segmenter _segmenter;
  final Set<int> _edited = {};

  /// Tell the controller the user changed this sentence by hand. A re-check
  /// that arrives afterwards is reported but not applied.
  void markEdited(int sentence) => _edited.add(sentence);

  /// Runs dictation over [source] until it ends. The returned stream closes
  /// after the last sentence has been re-checked.
  Stream<DictationUpdate> run(AudioSource source) {
    final out = StreamController<DictationUpdate>();
    void emit(DictationUpdate u) {
      if (!out.isClosed) out.add(u);
    }

    unawaited(() async {
      var nextId = 0;
      _Sentence? open; // the sentence still being spoken, if any
      var liveBusy = false;
      var sinceLiveMs = 0;
      var silenceMs = 0;
      final background = <Future<void>>[];

      void close() {
        final s = open;
        if (s == null) return;
        open = null;
        background.add(_recheck(s, emit));
      }

      void endPart(Float32List samples) {
        final s = open!;
        final part = s.parts.length;
        s.parts.add(samples);
        s.heard.add(null);
        s.audioMs += samples.length * 1000 ~/ sampleRate;
        s.hearing.add(_hear(s, part, samples, emit));
        // The second opinion reads each part as soon as it ends, so little is left at the pause.
        final c = check;
        if (c != null) s.checking.add(c.transcribe(samples, prompt: prompt).then<String?>((t) => t, onError: (Object _) => null));
        silenceMs = 0;
        if (s.audioMs >= maxSentenceMs) close();
      }

      try {
        await for (final chunk in source.chunks()) {
          final chunkMs = chunk.length * 1000 ~/ sampleRate;
          for (final event in _segmenter.add(chunk)) {
            switch (event) {
              case SpeechStart():
                open ??= _Sentence(++nextId);
                sinceLiveMs = 0;
              case SpeechEnd():
                endPart(event.samples);
            }
          }
          if (!_segmenter.inSpeech) {
            // The segmenter has already waited its own pause before ending the part.
            if (open != null && open!.parts.isNotEmpty) {
              silenceMs += chunkMs;
              if (silenceMs + _segmenter.pauseMs >= sentencePauseMs) close();
            }
            continue;
          }
          sinceLiveMs += chunkMs;
          if (sinceLiveMs < liveIntervalMs || liveBusy) continue; // never queue drafts: the newest audio wins
          sinceLiveMs = 0;
          liveBusy = true;
          final s = open!;
          final part = s.parts.length;
          final snapshot = _segmenter.current;
          background.add(() async {
            try {
              final text = await live.transcribe(snapshot, prompt: prompt);
              if (s.parts.length == part && !s.closed) {
                final draft = [...s.heardSoFar, text].where((t) => t.isNotEmpty).join(' ');
                if (draft.isNotEmpty) emit(LiveText(s.id, draft));
              }
            } catch (e) {
              if (s.parts.length == part && !s.closed) emit(EngineFailed(s.id, stage: 'live', error: e));
            } finally {
              liveBusy = false;
            }
          }());
        }
        final tail = _segmenter.flush();
        if (tail != null) {
          open ??= _Sentence(++nextId);
          endPart(tail.samples);
        }
        close();
        // A re-check can add nothing new to this list, so one pass is enough.
        await Future.wait(background);
      } finally {
        await out.close();
      }
    }());
    return out.stream;
  }

  /// The fast engine reads one finished part.
  Future<void> _hear(_Sentence s, int part, Float32List samples, void Function(DictationUpdate) emit) async {
    try {
      final text = await live.transcribe(samples, prompt: prompt);
      s.heard[part] = hasSpokenContent(text) ? text : ''; // noise or a hesitation sound: dropped
    } catch (e) {
      s.heard[part] = '';
      s.failed = true;
      emit(EngineFailed(s.id, stage: 'heard', error: e));
      return;
    }
    final soFar = s.heardSoFar.join(' ');
    if (soFar.isNotEmpty) emit(SentenceHeard(s.id, soFar));
  }

  /// The stronger engine reads the whole sentence once every part is heard.
  Future<void> _recheck(_Sentence s, void Function(DictationUpdate) emit) async {
    s.closed = true;
    await Future.wait(s.hearing);
    final keep = [for (var i = 0; i < s.parts.length; i++) if (s.heard[i]!.isNotEmpty) s.parts[i]];
    if (keep.isEmpty) return; // nothing but noise, or the fast engine failed on every part
    final heard = s.heardSoFar.join(' ');
    final audio = Float32List(keep.fold(0, (n, p) => n + p.length));
    var at = 0;
    for (final p in keep) {
      audio.setRange(at, at + p.length, p);
      at += p.length;
    }
    // The second opinion read each part as it ended. If it failed on any part
    // that is kept, the live text stands in for the whole sentence.
    // Null when the second opinion failed: the sentence is then compared with
    // the live text, and the failure is reported so the user knows the
    // doubtful words of this sentence may not be marked.
    final Future<String?> opinion = check == null
        ? Future.value(heard)
        : Future.wait(s.checking).then((texts) {
            final kept = [for (var i = 0; i < s.parts.length; i++) if (s.heard[i]!.isNotEmpty) texts[i]];
            if (kept.any((t) => t == null)) return null;
            final joined = kept.where((t) => t!.trim().isNotEmpty).join(' ');
            return joined.isEmpty ? heard : joined;
          });
    try {
      final better = await recheck.transcribe(audio, prompt: prompt);
      final second = await opinion;
      final other = second ?? heard;
      final merged = lexicon == null ? null : mergeTranscripts(other, better, lexicon!);
      emit(SentenceRechecked(
        s.id,
        heard: other,
        rechecked: better,
        applied: !_edited.contains(s.id),
        differences: diffWords(other, better),
        criticalWords: criticalWordsIn(better),
        merged: merged,
        likelyAside: lexicon != null && isLikelyAside(merged?.text ?? better, lexicon!),
      ));
      if (second == null) emit(EngineFailed(s.id, stage: 'check', error: 'The second-opinion engine failed on this sentence.'));
    } catch (e) {
      emit(EngineFailed(s.id, stage: 'recheck', error: e));
    }
  }
}

/// One sentence being assembled from the parts spoken between short pauses.
class _Sentence {
  _Sentence(this.id);

  final int id;
  final List<Float32List> parts = [];

  /// The fast engine's text per part; null until heard, empty if dropped.
  final List<String?> heard = [];
  final List<Future<void>> hearing = [];

  /// The second-opinion engine's text per part; null where it failed.
  final List<Future<String?>> checking = [];
  int audioMs = 0;
  bool closed = false;
  bool failed = false;

  /// Texts of the parts heard so far, in spoken order, without dropped parts.
  List<String> get heardSoFar => [for (final t in heard) if (t != null && t.isNotEmpty) t];
}
