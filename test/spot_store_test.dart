import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/spot.dart';
import 'package:lampion/spot_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// All places here are made up.
const start = Spot(
  id: 's00000000001',
  name: 'START',
  kind: Kind.start,
  lat: 52.1015,
  lon: 19.5975,
);
const hungFlag = Spot(
  id: 's00000000002',
  name: 'S1',
  code: 'AB',
  person: 'Kasia',
  status: Status.hung,
  lat: 52,
  lon: 19.601,
  note: 'źródło, "duże"\ndrzewo',
  hungLat: 52.2,
  hungLon: 19.7,
  accuracy: 4.5,
  hungAt: '2027-01-10T06:30:00',
  extra: {'colour': 'red'},
);

/// Every value of a spot, so that two spots can be compared.
List<Object?> values(Spot s) => [
  s.id, s.name, s.code, s.kind, s.person, s.status, s.lat, s.lon, //
  s.note, s.hungLat, s.hungLon, s.accuracy, s.hungAt, s.extra,
];

void main() {
  late Directory folder;
  late SpotStore store;

  SpotStore openStore() =>
      SpotStore(factory: databaseFactoryFfi, path: '${folder.path}/test.db');

  setUp(() {
    folder = Directory.systemTemp.createTempSync('lampion_test');
    store = openStore();
  });

  tearDown(() async {
    await store.close();
    folder.deleteSync(recursive: true);
  });

  test('is empty at first', () async {
    expect(await store.load(), isEmpty);
  });

  test('keeps every value, and the order, after a restart', () async {
    await store.saveNewList([start, hungFlag]);
    await store.close();
    store = openStore();

    final spots = await store.load();
    expect(spots.map(values), [values(start), values(hungFlag)]);
  });

  test('does not replace a saved list', () async {
    await store.saveNewList([start]);
    await expectLater(
      store.saveNewList([hungFlag]),
      throwsA(isA<ListExistsException>()),
    );
    expect((await store.load()).single.name, 'START');
  });

  test('saves nothing if one spot fails', () async {
    // The same id twice makes the second spot fail.
    await expectLater(
      store.saveNewList([start, start]),
      throwsA(isA<DatabaseException>()),
    );
    expect(await store.load(), isEmpty);
  });
}
