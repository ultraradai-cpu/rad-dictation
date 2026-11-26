import 'package:rad_core/rad_core.dart';
import 'package:test/test.dart';

void main() {
  var tick = 0;
  DateTime clock() => DateTime.utc(2026, 1, 1).add(Duration(seconds: tick++));
  Report fresh() => Report('r1', clock: clock);

  group('editing', () {
    test('append and edit build the text', () {
      final r = fresh()
        ..append(Section.findings, 'Liver is normal.', source: Source.voice)
        ..edit(Section.findings, 9, 6, 'enlarged', source: Source.keyboard);
      expect(r.text(Section.findings), 'Liver is enlarged.');
      expect(r.text(Section.impression), '');
    });
    test('an edit outside the text is refused and not recorded', () {
      final r = fresh()..append(Section.findings, 'abc', source: Source.voice);
      expect(() => r.edit(Section.findings, 2, 5, 'x', source: Source.keyboard), throwsA(isA<ReportError>()));
      expect(r.events, hasLength(1));
      expect(r.text(Section.findings), 'abc');
    });
    test('an edit that changes nothing records nothing', () {
      final r = fresh()..edit(Section.findings, 0, 0, '', source: Source.keyboard);
      expect(r.events, isEmpty);
    });
    test('each event keeps its source and the text it removed', () {
      final r = fresh()
        ..append(Section.findings, 'right kidney', source: Source.voice)
        ..edit(Section.findings, 0, 5, 'left', source: Source.correction);
      final e = r.events.last as TextEdit;
      expect(e.source, Source.correction);
      expect(e.deleted, 'right');
      expect(e.inserted, 'left');
    });
  });

  group('undo and redo', () {
    test('undo restores the previous text, redo brings the edit back', () {
      final r = fresh()
        ..append(Section.findings, 'one', source: Source.voice)
        ..append(Section.findings, ' two', source: Source.voice)
        ..undo();
      expect(r.text(Section.findings), 'one');
      r.redo();
      expect(r.text(Section.findings), 'one two');
    });
    test('a new edit after undo clears redo', () {
      final r = fresh()
        ..append(Section.findings, 'one', source: Source.voice)
        ..undo()
        ..append(Section.findings, 'other', source: Source.voice);
      expect(r.canRedo, isFalse);
      expect(() => r.redo(), throwsA(isA<ReportError>()));
    });
    test('undo with nothing to undo is refused', () {
      expect(() => fresh().undo(), throwsA(isA<ReportError>()));
    });
    test('undo is kept in the history, not erased from it', () {
      final r = fresh()
        ..append(Section.findings, 'one', source: Source.voice)
        ..undo();
      expect(r.events.map((e) => e.runtimeType), [TextEdit, Undo]);
    });
  });

  group('sign-off', () {
    test('a signed report refuses edits and undo', () {
      final r = fresh()
        ..append(Section.findings, 'x', source: Source.voice)
        ..sign('Dr A');
      expect(r.isSigned, isTrue);
      expect(r.signedBy, 'Dr A');
      expect(() => r.append(Section.findings, 'y', source: Source.voice), throwsA(isA<ReportError>()));
      expect(() => r.undo(), throwsA(isA<ReportError>()));
      expect(r.text(Section.findings), 'x');
    });
    test('signing needs a name', () {
      expect(() => fresh().sign('  '), throwsA(isA<ReportError>()));
    });
    test('reopening needs a reason, is recorded, and allows edits again', () {
      final r = fresh()..sign('Dr A');
      expect(() => r.reopen(''), throwsA(isA<ReportError>()));
      r.reopen('wrong side in impression');
      r.append(Section.impression, 'Left renal calculus.', source: Source.keyboard);
      expect(r.isSigned, isFalse);
      expect(r.events.whereType<Reopen>().single.reason, 'wrong side in impression');
    });
    test('an unsigned report cannot be reopened', () {
      expect(() => fresh().reopen('reason'), throwsA(isA<ReportError>()));
    });
  });

  group('replay', () {
    test('replaying the events rebuilds the same report', () {
      final r = fresh()
        ..append(Section.findings, 'Liver normal.', source: Source.voice)
        ..append(Section.impression, 'Normal study.', source: Source.template)
        ..undo()
        ..redo()
        ..edit(Section.findings, 0, 5, 'Spleen', source: Source.keyboard)
        ..sign('Dr A');
      final json = [for (final e in r.events) e.toJson()];
      final copy = Report.replay('r1', json.map(ReportEvent.fromJson));
      for (final s in Section.values) {
        expect(copy.text(s), r.text(s));
      }
      expect(copy.isSigned, isTrue);
      expect(copy.signedBy, 'Dr A');
      expect(copy.events, hasLength(r.events.length));
    });
    test('a history that does not fit the text is refused', () {
      final bad = TextEdit(section: Section.findings, offset: 0, deleted: 'abc', inserted: 'x', at: clock(), source: Source.keyboard);
      expect(() => Report.replay('r1', [bad]), throwsA(isA<ReportError>()));
    });
    test('an unknown event type is refused', () {
      expect(() => ReportEvent.fromJson({'type': 'mystery', 'at': '2026-01-01T00:00:00Z', 'source': 'voice'}), throwsFormatException);
    });
  });
}
