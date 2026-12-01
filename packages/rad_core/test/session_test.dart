import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  final lex = SetLexicon(
    medical: ['liver', 'kidney', 'calculus', 'fracture', 'lesion'],
    ordinary: ['the', 'is', 'normal', 'no', 'seen', 'right', 'left', 'in', 'a', 'thank', 'you', 'please', 'lever', 'acute'],
  );
  late Report report;
  late TwoPassController controller;
  late DictationSession session;
  var changes = 0;

  setUp(() {
    report = Report('r1');
    controller = TwoPassController(
      live: FakeEngine('fast', (c, a) async => ''),
      recheck: FakeEngine('strong', (c, a) async => ''),
      lexicon: lex,
    );
    changes = 0;
    session = DictationSession(report: report, controller: controller)..onChange = () => changes++;
  });

  SentenceRechecked rechecked(int n, String heard, String better, {bool applied = true, bool aside = false}) => SentenceRechecked(
        n,
        heard: heard,
        rechecked: better,
        applied: applied,
        differences: diffWords(heard, better),
        criticalWords: const [],
        merged: mergeTranscripts(heard, better, lex),
        likelyAside: aside,
      );
  String findings() => report.text(Section.findings);

  test('draft text is shown but not written into the report', () {
    session.handle(LiveText(1, 'the liv'));
    expect(session.liveText, 'the liv');
    expect(findings(), '');
    expect(report.events, isEmpty);
    expect(changes, 1);
  });

  test('a heard sentence is written, grows, and is replaced by the re-check', () {
    session.handle(SentenceHeard(1, 'the lever is normal'));
    expect(findings(), 'The lever is normal');
    session.handle(SentenceHeard(1, 'the lever is normal. no lesion seen'));
    expect(findings(), 'The lever is normal. No lesion seen');
    session.handle(rechecked(1, 'the lever is normal. no lesion seen', 'The liver is normal. No lesion seen.'));
    expect(findings(), 'The liver is normal. No lesion seen.');
    expect(session.sentences.single.rechecked, isTrue);
    expect(report.events.whereType<TextEdit>().last.source, Source.correction);
  });

  test('sentences follow each other with a space, and an earlier one can still change', () {
    session.handle(SentenceHeard(1, 'the lever is normal.'));
    session.handle(SentenceHeard(2, 'no fracture.'));
    expect(findings(), 'The lever is normal. No fracture.');
    session.handle(rechecked(1, 'the lever is normal.', 'The liver is normal.'));
    expect(findings(), 'The liver is normal. No fracture.');
    session.handle(rechecked(2, 'no fracture.', 'No acute fracture.'));
    expect(findings(), 'The liver is normal. No acute fracture.');
  });

  test('a sentence stays in the section it started in', () {
    session.handle(SentenceHeard(1, 'the liver is normal.'));
    session.target = Section.impression;
    session.handle(SentenceHeard(2, 'normal.'));
    session.handle(rechecked(1, 'the liver is normal.', 'The liver is normal.'));
    expect(findings(), 'The liver is normal.');
    expect(report.text(Section.impression), 'Normal.');
  });

  test('a critical difference is listed for review until the radiologist has looked', () {
    session.handle(SentenceHeard(1, 'calculus in the right kidney'));
    session.handle(rechecked(1, 'calculus in the right kidney', 'calculus in the left kidney'));
    expect(session.toReview.single.hasCritical, isTrue);
    session.markReviewed(1);
    expect(session.toReview, isEmpty);
  });

  test('critical sentences come first in the review list', () {
    session.handle(SentenceHeard(1, 'the liver is normal'));
    session.handle(rechecked(1, 'the liver is normal', 'the kidney is normal'));
    session.handle(SentenceHeard(2, 'calculus in the right kidney'));
    session.handle(rechecked(2, 'calculus in the right kidney', 'calculus in the left kidney'));
    expect([for (final s in session.toReview) s.number], [2, 1]);
  });

  test('a sentence the user typed into is not changed by the re-check; the re-check is kept as a suggestion', () {
    session.handle(SentenceHeard(1, 'the lever is normal.'));
    session.userEdit(Section.findings, 4, 5, 'spleen');
    expect(findings(), 'The spleen is normal.');
    session.handle(rechecked(1, 'the lever is normal.', 'The liver is normal.'));
    expect(findings(), 'The spleen is normal.');
    expect(session.sentences.single.userEdited, isTrue);
    expect(session.sentences.single.suggestion, 'The liver is normal.');
    expect(session.toReview, hasLength(1));
  });

  test('typing before a sentence moves it; the re-check still lands in the right place', () {
    session.handle(SentenceHeard(1, 'the lever is normal.'));
    session.handle(SentenceHeard(2, 'no fracture.'));
    session.userEdit(Section.findings, 0, 0, 'Note: ');
    session.handle(rechecked(2, 'no fracture.', 'No acute fracture.'));
    expect(findings(), 'Note: The lever is normal. No acute fracture.');
    expect(session.sentences.last.userEdited, isFalse);
  });

  test('typing after a sentence leaves it alone', () {
    session.handle(SentenceHeard(1, 'the lever is normal.'));
    session.userEdit(Section.findings, findings().length, 0, ' Typed.');
    session.handle(rechecked(1, 'the lever is normal.', 'The liver is normal.'));
    expect(findings(), 'The liver is normal. Typed.');
  });

  test('a side remark is taken out, listed, and can be put back where it was said', () {
    session.handle(SentenceHeard(1, 'the liver is normal.'));
    session.handle(SentenceHeard(2, 'thank you please.'));
    session.handle(SentenceHeard(3, 'no fracture.'));
    expect(findings(), 'The liver is normal. Thank you please. No fracture.');
    session.handle(rechecked(2, 'thank you please.', 'Thank you please.', aside: true));
    expect(findings(), 'The liver is normal. No fracture.');
    expect(session.asides.single.text, 'Thank you please.');
    expect(session.toReview, isEmpty);
    session.restoreAside(2);
    expect(findings(), 'The liver is normal. Thank you please. No fracture.');
    expect(session.asides, isEmpty);
  });

  test('after an undo the session stops changing earlier sentences but new ones still arrive', () {
    session.handle(SentenceHeard(1, 'the lever is normal.'));
    session.handle(SentenceHeard(2, 'no fracture.'));
    session.undo();
    expect(findings(), 'The lever is normal.');
    session.handle(rechecked(1, 'the lever is normal.', 'The liver is normal.'));
    expect(findings(), 'The lever is normal.');
    expect(session.sentences.first.suggestion, 'The liver is normal.');
    session.handle(SentenceHeard(3, 'no lesion.'));
    expect(findings(), 'The lever is normal. No lesion.');
  });

  test('nothing is written into a signed report', () {
    session.handle(SentenceHeard(1, 'the liver is normal.'));
    report.sign('Dr Test');
    session.handle(SentenceHeard(2, 'no fracture.'));
    session.handle(rechecked(1, 'the liver is normal.', 'The kidney is normal.'));
    expect(findings(), 'The liver is normal.');
  });

  test('an engine failure is kept and the text stands', () {
    session.handle(SentenceHeard(1, 'the liver is normal.'));
    session.handle(EngineFailed(1, stage: 'recheck', error: 'boom'));
    expect(session.failures.single.stage, 'recheck');
    expect(findings(), 'The liver is normal.');
  });

  test('runs end to end over audio with scripted engines', () async {
    final live = FakeEngine('fast', (c, a) async => 'the lever is normal');
    final strong = FakeEngine('strong', (c, a) async => 'The liver is normal.');
    final r = Report('r2');
    final s = DictationSession(report: r, controller: TwoPassController(live: live, recheck: strong, lexicon: lex));
    await s.run(MemoryAudioSource(audio([(300, false), (1500, true), (2600, false)])));
    expect(r.text(Section.findings), 'The liver is normal.');
    expect(s.liveText, '');
  });

  test('a second recording carries on numbering and does not disturb the first', () {
    session.handle(SentenceHeard(1, 'the lever is normal.'));
    session.handle(rechecked(1, 'the lever is normal.', 'The liver is normal.'));
    session.startRecording(TwoPassController(
      live: FakeEngine('fast', (c, a) async => ''),
      recheck: FakeEngine('strong', (c, a) async => ''),
      lexicon: lex,
    ));
    session.handle(SentenceHeard(1, 'no fracture.'));
    session.handle(rechecked(1, 'no fracture.', 'No acute fracture.'));
    expect(findings(), 'The liver is normal. No acute fracture.');
    expect([for (final s in session.sentences) s.number], [1, 2]);
  });
}
