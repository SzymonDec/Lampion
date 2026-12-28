import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/core/event_map.dart';
import 'package:lampion/core/spots_csv.dart';

// The example is a made-up place.
void main() {
  final bytes = File('examples/phone-map.json').readAsBytesSync();
  final map = readMap(bytes).map;
  final spots = readSpots(File('examples/spots.csv').readAsBytesSync()).spots;

  /// The example file with one thing changed.
  List<int> changed(String key, Object? value) => utf8.encode(
    jsonEncode({...jsonDecode(utf8.decode(bytes)) as Map, key: value}),
  );

  void expectProblem(List<int> bytes, String message) => expect(
    () => readMap(bytes),
    throwsA(
      isA<MapFileException>().having(
        (e) => e.message,
        'message',
        contains(message),
      ),
    ),
  );

  test('puts the flags where the laptop puts them', () {
    for (final (name, x, y) in [('S1', 837, 180), ('S3', 435, 672)]) {
      final spot = spots.firstWhere((s) => s.name == name);
      final p = map.toPixel(spot.lat, spot.lon);
      expect(p.x, closeTo(x, 1), reason: name);
      expect(p.y, closeTo(y, 1), reason: name);
    }
  });

  test('knows which position a pixel shows', () {
    final p = map.toPosition(500, 400);
    expect(p.lat, closeTo(52.100504, 0.000002));
    expect(p.lon, closeTo(19.598783, 0.000002));
  });

  test('gives the same position after going there and back', () {
    for (final (lat, lon) in [
      for (final s in spots) (s.lat, s.lon),
      (map.lat0, map.lon0),
      (52.11, 19.62), // outside the map
    ]) {
      final p = map.toPixel(lat, lon);
      final back = map.toPosition(p.x, p.y);
      expect(back.lat, closeTo(lat, 1e-9));
      expect(back.lon, closeTo(lon, 1e-9));
    }
  });

  test('knows what is on the map', () {
    expect(map.contains(52.1012, 19.6010), isTrue);
    expect(map.contains(52.2, 19.6), isFalse);
    expect(map.contains(52.1, 19.7), isFalse);
  });

  test('reads the picture, and keeps every number when saved', () {
    final file = readMap(bytes);
    expect(file.jpeg.take(2), [0xFF, 0xD8]);
    expect((map.width, map.height, map.name), (1514, 893, 'example-map'));
    final saved = jsonDecode(jsonEncode(map)) as Map<String, Object?>;
    expect(EventMap.fromJson(saved).toJson(), map.toJson());
  });

  test('reads the same map in the background', () async {
    final file = await readMapInBackground(bytes);
    expect(file.map.toJson(), map.toJson());
    await expectLater(
      readMapInBackground(utf8.encode('{')),
      throwsA(isA<MapFileException>()),
    );
  });

  test('tells a map from a list', () {
    expect(looksLikeMap(bytes), isTrue);
    expect(looksLikeMap(utf8.encode('\uFEFF\r\n {"a": 1}')), isTrue);
    expect(looksLikeMap(File('examples/spots.csv').readAsBytesSync()), isFalse);
    expect(looksLikeMap([]), isFalse);
  });

  test('explains what is wrong with a map file', () {
    expectProblem(bytes.sublist(0, 5000), 'Only a part');
    expectProblem(utf8.encode('{"name": "other"}'), 'not a Lampion file');
    expectProblem(utf8.encode('[1, 2]'), 'not a Lampion file');
    expectProblem(changed('lampion_map', 2), 'newer Lampion');
    expectProblem(changed('x', [1, 2, 3]), 'damaged');
    expectProblem(changed('x', [0, 0, 0, 0]), 'damaged');
    expectProblem(changed('width', 0), 'damaged');
    expectProblem(changed('lat0', null), 'damaged');
    expectProblem(changed('jpeg', '???'), 'damaged');
    expectProblem(changed('jpeg', 'AAAA'), 'damaged');
    expectProblem(changed('jpeg', null), 'damaged');
  });

  test('measures distances', () {
    expect(metresBetween(52.1, 19.6, 52.1, 19.6), 0);
    // One thousandth of a degree north is 111 m, and here 68 m east.
    expect(metresBetween(52.1, 19.6, 52.101, 19.6), closeTo(111.2, 0.1));
    expect(metresBetween(52.1, 19.6, 52.1, 19.601), closeTo(68.3, 0.1));
  });
}
