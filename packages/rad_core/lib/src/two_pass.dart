/// The two-pass dictation controller.
///
/// While the radiologist speaks, a fast engine re-reads the sentence so far
/// and the text appears as a draft. At each pause, the fast engine reads the
/// whole sentence once more, then a stronger engine re-checks it in the
/// background. Where the two disagree, the sentence is flagged.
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

/// The speaker paused. This is the fast engine's text for the whole sentence.
class SentenceHeard extends DictationUpdate {
  SentenceHeard(super.sentence, this.text);
  final String text;
}

/// The stronger engine has re-checked the sentence.
class SentenceRechecked extends DictationUpdate {
  SentenceRechecked(
    super.sentence, {
    required this.heard,
    required this.rechecked,
    required this.applied,
    required this.differences,
    required this.criticalWords,
    this.merged,
  });

  /// The fast engine's text.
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

  /// `live`, `heard` or `recheck`.
  final String stage;
  final Object error;
}

class TwoPassController {
  TwoPassController({
    required this.live,
    required this.recheck,
    Segmenter? segmenter,
    this.liveIntervalMs = 300,
    this.prompt,
    this.lexicon,
  }) : _segmenter = segmenter ?? Segmenter();

  /// Fast engine for draft text.
  final SpeechEngine live;

  /// Stronger engine for the background re-check.
  final SpeechEngine recheck;

  /// How much new audio must arrive before the draft is refreshed.
  final int liveIntervalMs;

  /// Vocabulary hint passed to both engines.
  final String? prompt;

  /// Word lists used to merge the two engines' text. Without it, the re-check
  /// text is shown as it is and every difference counts as a flag.
  final Lexicon? lexicon;

  final Segmenter _segmenter;
  final Set<int> _edited = {};
  final Set<int> _finished = {};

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
      var sentence = 0;
      var liveBusy = false;
      var sinceLiveMs = 0;
      final background = <Future<void>>[];
      try {
        await for (final chunk in source.chunks()) {
          for (final event in _segmenter.add(chunk)) {
            switch (event) {
              case SpeechStart():
                sentence++;
                sinceLiveMs = 0;
              case SpeechEnd():
                background.add(_finish(sentence, event.samples, emit));
            }
          }
          if (!_segmenter.inSpeech) continue;
          sinceLiveMs += chunk.length * 1000 ~/ sampleRate;
          if (sinceLiveMs < liveIntervalMs || liveBusy) continue; // never queue drafts: the newest audio wins
          sinceLiveMs = 0;
          liveBusy = true;
          final id = sentence;
          final snapshot = _segmenter.current;
          background.add(() async {
            try {
              final text = await live.transcribe(snapshot, prompt: prompt);
              if (!_finished.contains(id)) emit(LiveText(id, text));
            } catch (e) {
              if (!_finished.contains(id)) emit(EngineFailed(id, stage: 'live', error: e));
            } finally {
              liveBusy = false;
            }
          }());
        }
        final tail = _segmenter.flush();
        if (tail != null) background.add(_finish(sentence, tail.samples, emit));
        await Future.wait(background);
      } finally {
        await out.close();
      }
    }());
    return out.stream;
  }

  Future<void> _finish(int id, Float32List samples, void Function(DictationUpdate) emit) async {
    _finished.add(id); // from here on, late drafts for this sentence are dropped
    final String heard;
    try {
      heard = await live.transcribe(samples, prompt: prompt);
    } catch (e) {
      emit(EngineFailed(id, stage: 'heard', error: e));
      return;
    }
    emit(SentenceHeard(id, heard));
    try {
      final better = await recheck.transcribe(samples, prompt: prompt);
      emit(SentenceRechecked(
        id,
        heard: heard,
        rechecked: better,
        applied: !_edited.contains(id),
        differences: diffWords(heard, better),
        criticalWords: criticalWordsIn(better),
        merged: lexicon == null ? null : mergeTranscripts(heard, better, lexicon!),
      ));
    } catch (e) {
      emit(EngineFailed(id, stage: 'recheck', error: e));
    }
  }
}
