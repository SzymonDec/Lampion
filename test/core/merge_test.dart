import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/core/merge.dart';
import 'package:lampion/core/spot.dart';

// All places here are made up.
const plan = Spot(
  id: 's1',
  name: 'S1',
  lat: 52.1,
  lon: 19.6,
  note: 'ditch',
  extra: {'colour': 'red'},
);
final hung = plan
    .hang(
      code: 'AB',
      at: DateTime(2027),
      fix: const Fix(lat: 52.2, lon: 19.7, accuracy: 5),
    )
    .withMoreNote('loose');

void main() {
  test('the plan decides what is planned, I decide what I hung', () {
    const newer = Spot(
      id: 's1',
      name: 'S7',
      lat: 52.3,
      lon: 19.8,
      person: 'Ola',
      note: 'big ditch',
      code: 'ZZ',
      status: Status.hung,
      extra: {'colour': 'blue', 'hung_by': 'Ola'},
    );
    final spot = mergeLists([hung], [newer]).spots.single;
    expect((spot.name, spot.person, spot.lat), ('S7', 'Ola', 52.3));
    expect((spot.code, spot.status, spot.hungLat), ('AB', Status.hung, 52.2));
    expect((spot.accuracy, spot.hungAt), (5, hung.hungAt));
    expect(spot.note, 'ditch; loose');
    expect(spot.extra, {'colour': 'blue', 'hung_by': ''});
  });

  test('a flag that another phone hung is hung here too', () {
    final spot = mergeLists([plan], [hung]).spots.single;
    expect((spot.code, spot.hungLat, spot.note), ('AB', 52.2, 'ditch; loose'));
  });

  test('a hanging I took back does not return with an older list', () {
    final back = hung.notHung();
    expect(mergeLists([back], [hung]).spots.single.status, Status.planned);
    // Someone else hung it later. That is another hanging.
    final other = plan.hang(code: 'QZ', at: DateTime(2028));
    expect(mergeLists([back], [other]).spots.single.code, 'QZ');
  });

  group('a flag I moved', () {
    final moved = plan.movedTo((lat: 52.11, lon: 19.61));

    test('stays there, and the plan is still known', () {
      final merged = mergeLists([moved], [plan]);
      expect(merged.spots.single.place, (lat: 52.11, lon: 19.61));
      expect(merged.spots.single.lat, 52.1);
      expect(merged.movedByBoth, isEmpty);
    });

    test('is not moved any more when the plan has it there', () {
      const there = Spot(id: 's1', name: 'S1', lat: 52.110001, lon: 19.61);
      final merged = mergeLists([moved], [there]);
      expect(merged.spots.single.movedLat, isNull);
      expect(merged.movedByBoth, isEmpty);
    });

    test('is reported when the plan moved it somewhere else', () {
      const elsewhere = Spot(id: 's1', name: 'S1', lat: 52.12, lon: 19.6);
      final merged = mergeLists([moved], [elsewhere]);
      expect(merged.spots.single.place, (lat: 52.11, lon: 19.61));
      expect(merged.spots.single.lat, 52.12);
      expect(merged.movedByBoth.single.id, 's1');
    });
  });

  test('new flags stay, and every name is there only once', () {
    Spot mine(String id, String name) => Spot(
      id: id,
      name: name,
      lat: 52.1,
      lon: 19.6,
      code: id,
      status: Status.hung,
    );
    final merged = mergeLists(
      [plan, mine('m1', 'New-1'), mine('m2', 's5'), mine('m3', 'New-2')],
      const [
        Spot(id: 'o1', name: 'New-1', lat: 52.1, lon: 19.6),
        Spot(id: 'o2', name: 'S5', lat: 52.1, lon: 19.6),
      ],
    );
    expect(merged.added, 2);
    expect(merged.removed.single.id, 's1');
    expect(merged.spots.map((s) => s.name), [
      'New-1',
      'S5',
      'New-2',
      's5-2',
      'New-3',
    ]);
    expect(merged.spots[2].label, 'm1');
  });
}
