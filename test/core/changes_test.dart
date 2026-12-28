import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/core/changes.dart';
import 'package:lampion/core/merge.dart';
import 'package:lampion/core/spot.dart';

final at = DateTime(2027, 1, 15, 7);

Spot spot(String id, {double lat = 52.1, String note = ''}) =>
    Spot(id: id, name: id, lat: lat, lon: 19.6, note: note);

Change change(int n, Map<String, Object?> set) =>
    (n: n, at: '', by: 'Kuba', seen: {}, set: set);

void main() {
  test('only what changed is written down', () {
    final flag = spot('a', note: 'wet');
    expect(difference(flag, flag), isEmpty);
    expect(difference(flag, flag.movedTo((lat: 52.2, lon: 19.7))), {
      'spot/a/+place': ['52.2', '19.7'],
    });
    expect(difference(flag, flag.hang(code: 'ab', at: at)).keys, [
      'spot/a/+hung',
    ]);
    expect(difference(flag, null), {'spot/a': null});
    expect(difference(null, flag).keys, [
      'spot/a',
      'spot/a/kind',
      'spot/a/name',
      'spot/a/note',
      'spot/a/+place',
      'spot/a/+hung',
    ]);
  });

  test('a hanging has the same seven values as on the laptop', () {
    final hung = spot('a').hang(
      code: 'ab',
      at: at,
      fix: const Fix(lat: 52.11, lon: 19.61, accuracy: 4),
    );
    final value = difference(spot('a'), hung)['spot/a/+hung']! as List;
    expect(value, ['AB', 'hung', '52.11', '19.61', '4.0', hung.hungAt, '']);
  });

  test('the newest value of what the list does not have yet', () {
    final mine = [
      change(1, {'spot/a/note': 'one'}),
      change(2, {'spot/a/note': 'two', 'spot/b/note': 'b'}),
      change(3, {'spot/a/note': 'three'}),
    ];
    expect(waitingParts(mine, 3), isEmpty);
    expect(waitingParts(mine, 1), {'spot/a/note': 'three', 'spot/b/note': 'b'});
  });

  test('an older list has nothing new', () {
    expect(isOlder({'x': 1}, {'x': 2}), isTrue);
    expect(isOlder({'x': 2}, {'x': 2}), isFalse, reason: 'the same list');
    expect(isOlder({'x': 3}, {'x': 2}), isFalse);
    expect(isOlder({'x': 1, 'y': 1}, {'x': 2}), isFalse);
  });

  test('every change is in one of the rows', () {
    final changes = [for (var n = 1; n <= 5; n++) change(n, {})];
    final rows = changesInRows(changes, 2);
    expect(rows, hasLength(2));
    expect(
      [
        for (final row in rows)
          for (final c in jsonDecode(row) as List) (c as Map)['n'],
      ],
      [1, 3, 5, 2, 4],
    );
  });

  group('a newer list that says what it has', () {
    Merged merge(List<Spot> mine, List<Spot> plan, Map<String, Object?> w) =>
        mergeLists(mine, plan, waiting: w);

    test('keeps what is not sent, and takes the rest from the list', () {
      final old = spot('a');
      final mine = old
          .hang(code: 'AB', at: at)
          .movedTo((lat: 52.2, lon: 19.6))
          .withMoreNote('mine');
      final plan = spot('a', lat: 52.3, note: 'plan');
      final all = merge([mine], [plan], difference(old, mine)).spots.single;
      expect(
        (all.code, all.place.lat, all.lat, all.note),
        ('AB', 52.2, 52.3, 'mine'),
      );
      final none = merge([mine], [plan], {}).spots.single;
      expect((none.code, none.place.lat, none.note), ('', 52.3, 'plan'));
    });

    test('a flag that I moved back stays where I put it', () {
      // The list knows that I moved it, but not that I moved it back.
      final result = merge([spot('a')], [spot('a', lat: 52.2)], {
        'spot/a/+place': ['52.1', '19.6'],
      });
      expect(result.spots.single.place.lat, 52.1);
    });

    test('a hung flag that is gone stays only if the list did not know it', () {
      final mine = spot('a').hang(code: 'AB', at: at);
      final waiting = difference(spot('a'), mine);
      expect(merge([mine], [spot('b')], waiting).spots, hasLength(2));
      final gone = merge([mine], [spot('b')], {});
      expect((gone.spots.length, gone.removed.single.id), (1, 'a'));
    });

    test('a new flag that I removed does not come back', () {
      final result = merge([spot('a')], [spot('a'), spot('b')], {
        'spot/a': null,
      });
      expect(result.spots.single.id, 'b');
      expect(result.removed, isEmpty);
    });
  });
}
