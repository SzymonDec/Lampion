import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/core/spot.dart';

// All places here are made up.
const planned = Spot(
  id: 's00000000001',
  name: 'S1',
  lat: 52.1,
  lon: 19.6,
  person: 'Kasia',
  note: 'ditch',
  extra: {'colour': 'red'},
);
const near = Fix(lat: 52.2, lon: 19.7, accuracy: 20);
final at = DateTime(2027, 1, 10, 6, 30, 5, 123);

void main() {
  test('hanging saves the code, time and position', () {
    final hung = planned.hang(code: ' ab ', at: at, fix: near);
    expect(hung.code, 'AB');
    expect(hung.status, Status.hung);
    expect(hung.hungAt, startsWith('2027-01-10T06:30:05'));
    expect(
      DateTime.parse(hung.hungAt).toLocal(),
      DateTime(2027, 1, 10, 6, 30, 5),
    );
    expect((hung.hungLat, hung.hungLon, hung.accuracy), (52.2, 19.7, 20));
  });

  test('hanging never changes the planned place or the rest', () {
    final hung = planned
        .hang(code: 'AB', at: at, fix: near)
        .withCode('CD')
        .withBetterPosition(const Fix(lat: 52.3, lon: 19.8, accuracy: 3));
    for (final s in [hung, hung.notHung()]) {
      expect((s.id, s.name, s.lat, s.lon), ('s00000000001', 'S1', 52.1, 19.6));
      expect((s.person, s.note), ('Kasia', 'ditch'));
      expect(s.extra['colour'], 'red');
    }
  });

  test('uses only a better position, and only for a flag that hangs', () {
    const better = Fix(lat: 52.3, lon: 19.8, accuracy: 5);
    const worse = Fix(lat: 52.4, lon: 19.9, accuracy: 60);
    final hung = planned.hang(code: 'AB', at: at, fix: near);

    expect(hung.withBetterPosition(better).hungLat, 52.3);
    expect(hung.withBetterPosition(worse).hungLat, 52.2);
    expect(
      planned.hang(code: 'AB', at: at).withBetterPosition(worse).hungLat,
      52.4,
    );
    expect(planned.withBetterPosition(better).hungLat, isNull);
  });

  test('correcting the code keeps the time and position', () {
    final hung = planned.hang(code: 'AB', at: at, fix: near);
    final s = hung.withCode('ac');
    expect((s.code, s.hungAt, s.hungLat), ('AC', hung.hungAt, 52.2));
  });

  test('a flag that is not hung after all is planned again', () {
    final s = planned.hang(code: 'AB', at: at, fix: near).notHung();
    expect((s.status, s.code, s.hungAt), (Status.planned, '', ''));
    expect((s.hungLat, s.hungLon, s.accuracy), (null, null, null));
  });

  test('"Not hung" remembers which hangings were taken back', () {
    final first = planned.hang(code: 'AB', at: at);
    final second = first.notHung().hang(code: 'CD', at: DateTime(2027, 1, 11));
    final s = second.notHung();
    expect((s.tookBack(first), s.tookBack(second)), (true, true));
    expect(s.tookBack(planned.hang(code: 'EF', at: DateTime(2028))), isFalse);
    expect(s.tookBack(planned), isFalse);
    expect(planned.notHung().extra, planned.extra);
  });

  test('writes the time with its offset', () {
    String at(Duration offset) =>
        timeWithOffset(DateTime(2027, 1, 15, 7, 10, 5, 999), offset: offset);
    expect(at(const Duration(hours: 1)), '2027-01-15T07:10:05+01:00');
    expect(at(Duration.zero), '2027-01-15T07:10:05+00:00');
    expect(
      at(-const Duration(hours: 3, minutes: 30)),
      '2027-01-15T07:10:05-03:30',
    );
  });

  test('a moved flag keeps its planned place, and can go back', () {
    final moved = planned.movedTo((lat: 52.15, lon: 19.65));
    expect(moved.place, (lat: 52.15, lon: 19.65));
    expect((moved.lat, moved.lon), (52.1, 19.6));
    expect(
      (moved.status, moved.code, moved.note),
      (Status.planned, '', 'ditch'),
    );

    // Hanging and correcting don't move it.
    final hung = moved.hang(code: 'AB', at: at, fix: near).withCode('CD');
    expect(hung.place, moved.place);
    expect(hung.notHung().place, moved.place);

    final back = hung.movedTo(null);
    expect((back.movedLat, back.movedLon), (null, null));
    expect(back.place, (lat: 52.1, lon: 19.6));
    expect((back.code, back.hungLat, back.accuracy), ('CD', 52.2, 20));
  });

  test('a new note goes after the old one', () {
    expect(planned.withMoreNote(' wet ').note, 'ditch; wet');
    expect(planned.withMoreNote('  ').note, 'ditch');
  });

  test('gives the next name to a new flag', () {
    expect(nextNewName([]), 'New-1');
    expect(nextNewName(['S1', 'New-1', 'New-3', 'New-x']), 'New-4');
    expect(nextNewName(['new-9', 'New-10']), 'New-11');
  });

  test('a flag is called by its code as soon as it hangs', () {
    const flag = Spot(id: 's1', name: 'New-1', lat: 52.1, lon: 19.6);
    expect((flag.isNew, flag.label), (true, 'New-1'));
    expect(flag.withCode('AB').label, 'AB');
    expect((planned.isNew, planned.withCode('AB').label), (false, 'AB'));
    expect(planned.label, '(1)');
    String label(String name) =>
        Spot(id: 's1', name: name, lat: 52.1, lon: 19.6).label;
    expect(['4', 'S4', '4-2', 'START'].map(label), [
      '(4)',
      '(4)',
      '(4-2)',
      'START',
    ]);
  });

  test('finds a repeated code, but not on the flag itself', () {
    final spots = [planned.hang(code: 'AB', at: at)];
    expect(spotWithCode(spots, 'ab', exceptId: 'other')?.name, 'S1');
    expect(spotWithCode(spots, 'AB', exceptId: planned.id), isNull);
    expect(spotWithCode(spots, 'AC', exceptId: 'other'), isNull);
  });
}
