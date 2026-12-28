import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/core/new_flag.dart';
import 'package:lampion/core/spot.dart';

import '../phone/fakes.dart';

// All places here are made up.
const Place cross = (lat: 52.1, lon: 19.6);

/// A flag this many metres north of the cross.
Spot flag(String name, double metres, {Kind kind = Kind.flag}) => Spot(
  id: name,
  name: name,
  lat: 52.1 + metres / 111195,
  lon: 19.6,
  kind: kind,
);

void main() {
  final map = exampleMap.map;
  const good = Fix(lat: 52.1012, lon: 19.6010, accuracy: 30);

  test('GPS places the cross, but only when it is good', () {
    expect(gpsForCross(good, map, byHand: false), (lat: 52.1012, lon: 19.6010));
    expect(gpsForCross(null, map, byHand: false), isNull);
    const bad = Fix(lat: 52.1012, lon: 19.6010, accuracy: 31);
    expect(gpsForCross(bad, map, byHand: false), isNull);
    const outside = Fix(lat: 52.3, lon: 19.6, accuracy: 5);
    expect(gpsForCross(outside, map, byHand: false), isNull);
  });

  test('GPS never changes the cross after I touched the map', () {
    expect(gpsForCross(good, map, byHand: true), isNull);
  });

  test('offers a planned flag 20 m away, but not one 30 m away', () {
    expect(
      plannedNear([flag('S1', 20), flag('S2', 30)], cross).map((s) => s.name),
      ['S1'],
    );
  });

  test('offers no hung flags, and nothing that is not a flag', () {
    final hung = flag('S1', 5).hang(code: 'AB', at: DateTime(2027));
    expect(
      plannedNear([hung, flag('START', 5, kind: Kind.start)], cross),
      isEmpty,
    );
  });

  test('offers the nearest three', () {
    final spots = [
      for (final m in [20.0, 5.0, 15.0, 10.0]) flag('S$m', m),
    ];
    expect(plannedNear(spots, cross).map((s) => s.name), [
      'S5.0',
      'S10.0',
      'S15.0',
    ]);
  });

  test('looks where a flag was moved to, not where it was planned', () {
    expect(plannedNear([flag('S1', 100).movedTo(cross)], cross), hasLength(1));
    final away = flag('S2', 5).movedTo((lat: 52.11, lon: 19.6));
    expect(plannedNear([away], cross), isEmpty);
  });

  test('a draft without GPS stays without it', () {
    final draft = FlagDraft(
      code: 'AB',
      note: '',
      cross: cross,
      placed: false,
      at: DateTime(2027),
    );
    final read = FlagDraft.fromJson(draft.toJson());
    expect((read.fix, read.placed), (null, false));
  });
}
