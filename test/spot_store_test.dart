import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/event_map.dart';
import 'package:lampion/new_flag.dart';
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
  movedLat: 52.3,
  movedLon: 19.8,
  extra: {'colour': 'red'},
);

const map = EventMap(
  name: 'made up',
  width: 100,
  height: 80,
  metresPerPixel: 0.5,
  lat0: 52.1,
  lon0: 19.6,
  x: [50, 100000, -20000.5, 3],
  y: [40, -10000, -200000, 4],
);

Spot makeNew(String name) =>
    Spot(id: newId(), name: name, code: 'XY', lat: 52.1, lon: 19.6);

/// Every value of a spot, so that two spots can be compared.
List<Object?> values(Spot s) => [
  s.id, s.name, s.code, s.kind, s.person, s.status, s.lat, s.lon, //
  s.note, s.hungLat, s.hungLon, s.accuracy, s.hungAt, //
  s.movedLat, s.movedLon, s.extra,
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

    await store.update(start.id, (s) => s.notHung(), removePhoto: true);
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

  /// Makes a database exactly like an older version of the app did, with one
  /// flag that hangs.
  Future<void> saveWithOldApp({required int version}) async {
    await store.close();
    File('${folder.path}/test.db').deleteSync();
    final db = await databaseFactoryFfi.openDatabase('${folder.path}/test.db');
    await db.execute('''
      CREATE TABLE spots (
        position INTEGER PRIMARY KEY,
        id TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        code TEXT NOT NULL,
        kind TEXT NOT NULL,
        person TEXT NOT NULL,
        status TEXT NOT NULL,
        lat REAL NOT NULL,
        lon REAL NOT NULL,
        note TEXT NOT NULL,
        hung_lat REAL,
        hung_lon REAL,
        accuracy REAL,
        hung_at TEXT NOT NULL,
        extra TEXT NOT NULL
      )''');
    await db.insert('spots', {
      'id': 's00000000003',
      'name': 'S3',
      'code': 'CD',
      'kind': 'flag',
      'person': 'Kasia',
      'status': 'hung',
      'lat': 52.1,
      'lon': 19.6,
      'note': 'ditch',
      'hung_lat': 52.2,
      'hung_lon': 19.7,
      'accuracy': 4.5,
      'hung_at': '2027-01-10T06:30:00',
      'extra': '{"colour":"red"}',
    });
    if (version >= 2) {
      await db.execute(
        'CREATE TABLE photos (spot_id TEXT PRIMARY KEY, jpeg BLOB NOT NULL)',
      );
      await db.execute('CREATE TABLE photo_started (spot_id TEXT NOT NULL)');
      await db.insert('photos', {
        'spot_id': 's00000000003',
        'jpeg': Uint8List.fromList([7, 8]),
      });
    }
    if (version >= 3) {
      await db.execute('ALTER TABLE spots ADD COLUMN moved_lat REAL');
      await db.execute('ALTER TABLE spots ADD COLUMN moved_lon REAL');
      await db.execute(
        'CREATE TABLE map (details TEXT NOT NULL, picture TEXT NOT NULL)',
      );
    }
    if (version >= 4) {
      await db.execute('''
        CREATE TABLE history (
          number INTEGER PRIMARY KEY,
          spot_id TEXT NOT NULL,
          changed_at TEXT NOT NULL,
          before TEXT NOT NULL
        )''');
      await db.execute('''
        CREATE TABLE old_photos (
          number INTEGER PRIMARY KEY,
          spot_id TEXT NOT NULL,
          changed_at TEXT NOT NULL,
          jpeg BLOB NOT NULL
        )''');
    }
    await db.setVersion(version);
    await db.close();
    store = openStore();
  }

  for (final version in [1, 2, 3, 4]) {
    test('keeps what version $version of the database had', () async {
      await store.load();
      await saveWithOldApp(version: version);

      const expected = Spot(
        id: 's00000000003',
        name: 'S3',
        code: 'CD',
        person: 'Kasia',
        status: Status.hung,
        lat: 52.1,
        lon: 19.6,
        note: 'ditch',
        hungLat: 52.2,
        hungLon: 19.7,
        accuracy: 4.5,
        hungAt: '2027-01-10T06:30:00',
        extra: {'colour': 'red'},
      );
      expect((await store.load()).map(values), [values(expected)]);
      expect(await store.loadPhoto(expected.id), version >= 2 ? [7, 8] : null);

      // The new parts work too.
      expect(await store.loadMap(), isNull);
      await store.savePhoto(expected.id, Uint8List.fromList([1]));
      await store.saveMap(map, Uint8List.fromList([1]));
      expect(await store.loadMap(), isNotNull);
      await store.update(expected.id, (s) => s.withCode('EF'));
      expect((await store.history(expected.id)).single.code, 'CD');
      expect((await store.addNewFlag(makeNew)).name, 'New-1');
      await store.saveDraft('new', {'code': 'A'});
      expect(await store.load(), hasLength(2));
    });
  }

  test('adds new flags at the end, and finishes the draft', () async {
    await store.saveNewList([start, hungFlag]);
    await store.saveDraft(newFlagDraft, {'code': 'A'});
    await store.saveDraft(hungFlag.id, {'code': 'B'});
    final first = await store.addNewFlag(makeNew);
    await store.addNewFlag(makeNew);
    await store.close();

    store = openStore();
    final spots = await store.load();
    expect(spots.map((s) => s.name), ['START', 'S1', 'New-1', 'New-2']);
    expect(values(spots[2]), values(first));
    expect(await store.loadDraft(newFlagDraft), isNull);
    expect(await store.loadDraft(hungFlag.id), {'code': 'B'});
  });

  test('keeps the draft if the new flag could not be saved', () async {
    await store.saveNewList([start]);
    await store.saveDraft(newFlagDraft, {'code': 'A'});
    await expectLater(
      // An id that is there already.
      store.addNewFlag((name) => start),
      throwsA(isA<DatabaseException>()),
    );
    expect(await store.loadDraft(newFlagDraft), {'code': 'A'});
    expect(await store.load(), hasLength(1));
  });

  test('hides a flag but keeps it, and does not use its name again', () async {
    await store.saveNewList([start]);
    final flag = await store.addNewFlag(makeNew);
    await store.hide(flag.id);
    await store.close();

    store = openStore();
    expect((await store.load()).map((s) => s.name), ['START']);
    expect(values((await store.history(flag.id)).single), values(flag));
    expect((await store.addNewFlag(makeNew)).name, 'New-2');
  });

  test('keeps a draft after a restart, until it is removed', () async {
    final draft = FlagDraft(
      code: 'Ż1',
      note: 'ditch',
      cross: (lat: 52, lon: 19.6),
      placed: true,
      at: DateTime(2027, 1, 15, 7, 10, 5),
      fix: const Fix(lat: 52.1, lon: 19.7, accuracy: 5),
    );
    await store.saveDraft(newFlagDraft, {'code': 'older'});
    await store.saveDraft(newFlagDraft, draft.toJson());
    await store.close();

    store = openStore();
    final read = FlagDraft.fromJson((await store.loadDraft(newFlagDraft))!);
    expect((read.code, read.note, read.placed), ('Ż1', 'ditch', true));
    expect((read.cross, read.at), (draft.cross, draft.at));
    expect((read.fix!.lat, read.fix!.accuracy), (52.1, 5));
    await store.saveDraft(newFlagDraft, null);
    expect(await store.loadDraft(newFlagDraft), isNull);
  });

  test('a change can finish a draft in the same action', () async {
    await store.saveNewList([hungFlag]);
    await store.saveDraft(newFlagDraft, {'code': 'A'});
    await expectLater(
      store.update(
        hungFlag.id,
        (s) => throw Exception('stopped'),
        removeDraft: newFlagDraft,
      ),
      throwsException,
    );
    expect(await store.loadDraft(newFlagDraft), isNotNull);
    await store.update(
      hungFlag.id,
      (s) => s.withCode('CD'),
      removeDraft: newFlagDraft,
    );
    expect(await store.loadDraft(newFlagDraft), isNull);
  });

  test('keeps what a spot was before each change', () async {
    await store.saveNewList([start, hungFlag]);
    await store.update(hungFlag.id, (s) => s.withCode('CD'));
    await store.update(hungFlag.id, (s) => s.notHung());
    // Nothing changes, so nothing is written.
    await store.update(hungFlag.id, (s) => s);
    await store.close();

    store = openStore();
    final before = await store.history(hungFlag.id);
    expect(before.map((s) => s.code), ['AB', 'CD']);
    expect(values(before.first), values(hungFlag));
    expect(await store.history(start.id), isEmpty);
    expect((await store.load()).last.status, Status.planned);
  });

  test('writes neither the change nor the history if one fails', () async {
    await store.saveNewList([start, hungFlag]);
    await expectLater(
      store.update(hungFlag.id, (s) => throw Exception('stopped')),
      throwsException,
    );
    expect(await store.history(hungFlag.id), isEmpty);
    expect((await store.load()).map(values), [values(start), values(hungFlag)]);
  });

  test('keeps old photos', () async {
    await store.saveNewList([start, hungFlag]);
    for (final n in [1, 2]) {
      await store.savePhoto(hungFlag.id, Uint8List.fromList([n]));
    }
    await store.update(hungFlag.id, (s) => s.notHung(), removePhoto: true);
    expect(await store.loadPhoto(hungFlag.id), isNull);
    await store.close();

    final db = await databaseFactoryFfi.openDatabase('${folder.path}/test.db');
    final old = await db.query('old_photos', orderBy: 'number');
    await db.close();
    expect(old.map((row) => row['jpeg']), [
      [1],
      [2],
    ]);
    store = openStore();
  });

  List<String> pictures() => [
    for (final f in folder.listSync())
      if (f.path.endsWith('.jpg')) f.uri.pathSegments.last,
  ];

  test('keeps the map after a restart', () async {
    expect(await store.loadMap(), isNull);
    await store.saveNewList([start, hungFlag]);
    await store.saveMap(map, Uint8List.fromList([1, 2, 3]));
    await store.close();

    store = openStore();
    final saved = (await store.loadMap())!;
    expect(saved.map.toJson(), map.toJson());
    expect(saved.picture.readAsBytesSync(), [1, 2, 3]);
  });

  test('a new map replaces the old one, and the flags stay', () async {
    await store.saveNewList([start, hungFlag]);
    await store.saveMap(map, Uint8List.fromList([1]));
    await store.saveMap(map, Uint8List.fromList([2]));

    expect((await store.loadMap())!.picture.readAsBytesSync(), [2]);
    expect(pictures(), hasLength(1));
    expect((await store.load()).map(values), [values(start), values(hungFlag)]);
  });

  test('says when the map picture is gone, and takes a new one', () async {
    await store.saveMap(map, Uint8List.fromList([1]));
    (await store.loadMap())!.picture.deleteSync();
    await expectLater(store.loadMap(), throwsA(isA<FileSystemException>()));
    await store.saveMap(map, Uint8List.fromList([2]));
    expect(await store.loadMap(), isNotNull);
  });
}
