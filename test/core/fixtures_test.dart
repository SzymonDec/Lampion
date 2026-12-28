import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/core/event_map.dart';
import 'package:lampion/core/spot.dart';
import 'package:lampion/core/spots_csv.dart';

import 'fixtures.dart';

// The laptop has the same rules in Python. tools/make_fixtures.py saved its
// answers in test/fixtures, and the answers here must be the same.
void main() {
  group('reads a list like the laptop:', () {
    for (final list in fixture('lists.json') as List) {
      test(list['about'], () {
        final bytes = Encoding.getByName(list['encoding'])!
            .encode(list['text']);
        if (list['spots'] == null) {
          expect(() => readSpots(bytes), throwsA(isA<SpotsFileException>()));
          return;
        }
        final wanted = list['spots'] as List;
        final spots = readSpots(bytes).spots;
        expect(spots, hasLength(wanted.length));
        for (final (i, spot) in spots.indexed) {
          final found = _cells(spot);
          if (wanted[i]['id'] == 'new') {
            expect(found['id'], matches(RegExp(r'^s[0-9a-f]{11}$')));
            found['id'] = 'new';
          }
          expect(found, wanted[i]);
        }
      });
    }
  });

  test('shows the same label as the laptop', () {
    for (final f in fixture('labels.json') as List) {
      final spot = Spot(
        id: 's1',
        name: f['name'],
        code: f['code'],
        lat: 0,
        lon: 0,
      );
      expect(spot.label, f['label'], reason: '$f');
    }
  });

  test('puts places on the same pixel as the laptop', () {
    final f = fixture('map.json');
    final map = EventMap.fromJson(f['map']);
    for (final place in f['places'] as List) {
      final p = map.toPixel(place['lat'], place['lon']);
      expect(p.x, closeTo(place['x'], 0.1), reason: '$place');
      expect(p.y, closeTo(place['y'], 0.1), reason: '$place');
    }
  });

  test('measures the same distance as the laptop', () {
    for (final f in fixture('distances.json') as List) {
      final [double lat1, double lon1, double lat2, double lon2] = [
        for (final num v in f['places']) v.toDouble(),
      ];
      expect(
        metresBetween(lat1, lon1, lat2, lon2),
        closeTo(f['metres'], 0.01),
        reason: '$f',
      );
    }
  });

  test('distances on the phone are almost those of the laptop', () {
    // The phone uses a round earth and the laptop one that is a little flat.
    // That makes a difference of less than 4 m in a kilometre.
    for (final f in fixture('distances.json') as List) {
      final [double lat1, double lon1, double lat2, double lon2] = [
        for (final num v in f['places']) v.toDouble(),
      ];
      final num metres = f['metres'];
      expect(
        metresBetween(lat1, lon1, lat2, lon2),
        closeTo(metres, metres * 0.004),
        reason: '$f',
      );
    }
  });
}

/// The cells of one spot that are not empty.
Map<String, Object> _cells(Spot s) => {
  for (final MapEntry(:key, :value) in {
    ...s.extra,
    'id': s.id,
    'name': s.name,
    'code': s.code,
    'kind': s.kind.name,
    'person': s.person,
    'status': s.status.name,
    'lat': s.lat,
    'lon': s.lon,
    'note': s.note,
    'hung_lat': s.hungLat,
    'hung_lon': s.hungLon,
    'accuracy': s.accuracy,
    'hung_at': s.hungAt,
    'label': s.label,
  }.entries)
    if (value != null && value != '') key: value,
};
