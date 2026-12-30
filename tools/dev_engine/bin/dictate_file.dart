// Runs the two-pass controller over a recorded WAV with real speech models,
// playing the file at microphone speed, and prints what a user would see.
//
// Usage:
//   dart run bin/dictate_file.dart <file.wav> <parakeet_model_dir> [whisper_model | medasr:<model_dir>] [--fast] [--prompt=...]
//       [--medical=words.txt --english=words.txt --phrases=phrases.txt] [--personal=words.jsonl] [--recheck=end]
//       [--layers=medasr-live]
//
// --recheck=end holds every re-check until the recording has finished, as a sign-off pass would.
//
// The two word lists (one word per line) switch on the word-by-word merge. They are not kept in the repository.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dev_engine/process_engine.dart';
import 'package:rad_core/rad_core.dart';

/// Holds every request until [gate] opens, then passes it to [inner].
class DeferredEngine implements SpeechEngine {
  DeferredEngine(this.inner, this.gate);
  final SpeechEngine inner;
  final Future<void> gate;
  @override
  String get name => '${inner.name} (deferred)';
  @override
  Future<String> transcribe(Float32List samples, {String? prompt}) async {
    await gate;
    return inner.transcribe(samples, prompt: prompt);
  }
}

/// Opens a gate when the wrapped source has delivered all its audio.
class NotifyingSource implements AudioSource {
  NotifyingSource(this.inner);
  final AudioSource inner;
  final Completer<void> finished = Completer<void>();
  @override
  Stream<Float32List> chunks() async* {
    yield* inner.chunks();
    finished.complete();
  }
}

Future<void> main(List<String> argv) async {
  final args = argv.where((a) => !a.startsWith('--')).toList();
  if (args.length < 2) {
    stderr.writeln('usage: dictate_file.dart <file.wav> <parakeet_model_dir> [whisper_model] [--fast] [--prompt=...]');
    exit(64);
  }
  final promptArg = argv.where((a) => a.startsWith('--prompt=')).firstOrNull;
  final prompt = promptArg?.substring('--prompt='.length);
  final realTime = !argv.contains('--fast');
  List<String> words(String flag) {
    final a = argv.where((x) => x.startsWith('--$flag=')).firstOrNull;
    return a == null ? const [] : File(a.substring(flag.length + 3)).readAsLinesSync().map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  }

  final medical = words('medical'), english = words('english');
  final baseLexicon = medical.isEmpty && english.isEmpty ? null : SetLexicon(medical: medical, ordinary: english, phrases: words('phrases'));
  // --personal=<file>: the user's own word list (a journal file; see personal_words.dart).
  final personalPath = argv.where((a) => a.startsWith('--personal=')).map((a) => a.substring(11)).firstOrNull;
  final Lexicon? lexicon =
      baseLexicon == null || personalPath == null ? baseLexicon : PersonalLexicon(baseLexicon, PersonalWords.open(File(personalPath)));
  final python = Platform.environment['PYTHON'] ?? 'python3';
  final server = File.fromUri(Platform.script.resolve('../engine_server.py')).path;

  stdout.writeln('Loading models...');
  final live = await ProcessSpeechEngine.start('parakeet', python: python, server: server, args: ['parakeet', args[1]]);
  // The re-check engine: a Whisper model name, or "medasr:<model_dir>".
  final recheckArg = args.length > 2 ? args[2] : 'large-v3-turbo';
  final recheck = recheckArg.startsWith('medasr:')
      ? await ProcessSpeechEngine.start('medasr', python: python, server: server, args: ['medasr', recheckArg.substring(7)])
      : await ProcessSpeechEngine.start('whisper', python: python, server: server, args: ['whisper', recheckArg]);

  final clock = Stopwatch()..start();
  String t() => (clock.elapsedMilliseconds / 1000).toStringAsFixed(1).padLeft(6);
  final source = NotifyingSource(WavFileSource(File(args[0]), realTime: realTime));
  final atEnd = argv.contains('--recheck=end');
  // --layers=medasr-live: the re-check engine also writes the live text, and the first
  // engine (Parakeet) becomes the second opinion read at each pause, as in the app.
  final medasrLive = argv.contains('--layers=medasr-live');
  final strong = atEnd ? DeferredEngine(recheck, source.finished.future) : recheck;
  final controller = medasrLive
      ? TwoPassController(live: recheck, recheck: strong, check: live, prompt: prompt, lexicon: lexicon)
      : TwoPassController(live: live, recheck: strong, prompt: prompt, lexicon: lexicon);
  int? audioEndedAt;
  unawaited(source.finished.future.then((_) => audioEndedAt = clock.elapsedMilliseconds));
  var sentences = 0, flagged = 0, drafts = 0, needReview = 0, critical = 0;
  final heardAt = <int, int>{};
  final recheckWait = <double>[];

  await for (final u in controller.run(source)) {
    switch (u) {
      case LiveText():
        drafts++;
        stdout.writeln('${t()}s  draft  #${u.sentence}  ${u.text}');
      case SentenceHeard():
        heardAt[u.sentence] = clock.elapsedMilliseconds;
        stdout.writeln('${t()}s  HEARD  #${u.sentence}  ${u.text}');
      case SentenceRechecked():
        sentences++;
        recheckWait.add((clock.elapsedMilliseconds - heardAt[u.sentence]!) / 1000);
        if (u.enginesDisagree) flagged++;
        if (u.needsReview) needReview++;
        if (u.merged?.hasCritical ?? false) critical++;
        stdout.writeln('${t()}s  CHECK  #${u.sentence}  ${u.rechecked}');
        if (u.merged case final m?) {
          stdout.writeln('          MERGED: ${formatDictation(m.text).text}${u.likelyAside ? '   [likely side remark, kept out of the report]' : ''}');
          for (final d in m.decisions) {
            stdout.writeln('            $d');
          }
        } else {
          if (u.enginesDisagree) stdout.writeln('          differs: ${u.differences.join('; ')}');
          stdout.writeln('          formatted: ${formatDictation(u.rechecked).text}');
        }
        if (u.criticalWords.isNotEmpty) stdout.writeln('          critical words: ${u.criticalWords.join(', ')}');
      case EngineFailed():
        stdout.writeln('${t()}s  FAILED #${u.sentence}  ${u.stage}: ${u.error}');
    }
  }

  double mean(List<double> x) => x.isEmpty ? 0 : x.reduce((a, b) => a + b) / x.length;
  double worst(List<double> x) => x.isEmpty ? 0 : x.reduce((a, b) => a > b ? a : b);
  stdout.writeln('\nSentences: $sentences   engines differ at all: $flagged   need review after merge: $needReview   with a critical difference: $critical   draft updates: $drafts');
  stdout.writeln('Fast engine: ${live.computeSeconds.length} calls, mean ${mean(live.computeSeconds).toStringAsFixed(2)} s, worst ${worst(live.computeSeconds).toStringAsFixed(2)} s');
  stdout.writeln('Re-check engine: ${recheck.computeSeconds.length} calls, mean ${mean(recheck.computeSeconds).toStringAsFixed(2)} s, worst ${worst(recheck.computeSeconds).toStringAsFixed(2)} s');
  stdout.writeln('Wait from pause to re-checked text: mean ${mean(recheckWait).toStringAsFixed(1)} s, worst ${worst(recheckWait).toStringAsFixed(1)} s');
  if (audioEndedAt != null) stdout.writeln('After the recording ended, everything was re-checked ${((clock.elapsedMilliseconds - audioEndedAt!) / 1000).toStringAsFixed(1)} s later');
  await live.close();
  await recheck.close();
  exit(0);
}
