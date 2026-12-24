import 'dart:io';
import 'dart:typed_data';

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

  test('hangs ten flags, and keeps them after a restart each time', () async {
    await store.saveNewList([
      for (var n = 0; n < 10; n++)
        Spot(id: 's$n', name: 'S$n', lat: 52.1, lon: 19.6),
    ]);
    for (var n = 0; n < 10; n++) {
      await store.update(
        's$n',
        (s) => s.hang(
          code: 'A$n',
          at: DateTime(2027, 1, 10),
          fix: Fix(lat: 52.2, lon: 19.7, accuracy: n + 1),
        ),
      );
      await store.close();
      store = openStore();
      final hung = (await store.load()).where((s) => s.status == Status.hung);
      expect(hung.map((s) => s.code), [for (var i = 0; i <= n; i++) 'A$i']);
    }
  });

  test('says when the flag to change does not exist', () async {
    await store.saveNewList([start]);
    await expectLater(
      store.update('nobody', (s) => s.withCode('AB')),
      throwsStateError,
    );
  });

  test('keeps a photo, and replaces it with a new one', () async {
    await store.saveNewList([start]);
    await store.startPhoto(start.id);
    await store.savePhoto(start.id, Uint8List.fromList([1, 2]));
    await store.savePhoto(start.id, Uint8List.fromList([3]));
    await store.close();
    store = openStore();
    expect(await store.loadPhoto(start.id), [3]);
    expect(await store.startedPhoto(), isNull);

    await store.update(start.id, (s) => s.notHung(), deletePhoto: true);
    expect(await store.loadPhoto(start.id), isNull);
  });

  test('remembers after a restart which photo was started', () async {
    await store.startPhoto('s1');
    await store.close();
    store = openStore();
    expect(await store.startedPhoto(), 's1');
    await store.cancelPhoto();
    expect(await store.startedPhoto(), isNull);
  });

  test('refuses a photo it could not give back', () async {
    await expectLater(
      store.savePhoto('s1', Uint8List(maxPhotoBytes + 1)),
      throwsA(isA<PhotoTooLargeException>()),
    );
  });

  test('keeps a list that was saved by step 1 of the app', () async {
    await store.saveNewList([start, hungFlag]);
    await store.close();
    // Make the database look like it did before there were photos.
    final db = await databaseFactoryFfi.openDatabase('${folder.path}/test.db');
    await db.execute('DROP TABLE photos');
    await db.execute('DROP TABLE photo_started');
    await db.setVersion(1);
    await db.close();

    store = openStore();
    expect((await store.load()).map(values), [values(start), values(hungFlag)]);
    await store.savePhoto(start.id, Uint8List.fromList([1]));
    expect(await store.loadPhoto(start.id), [1]);
  });
}
