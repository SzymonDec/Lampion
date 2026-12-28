import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/core/event_map.dart';
import 'package:lampion/core/new_flag.dart';
import 'package:lampion/core/spot.dart';
import 'package:lampion/phone/spot_store.dart';
import 'package:lampion/core/spots_csv.dart';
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
    await store.saveList([start, hungFlag]);
    await store.close();
    store = openStore();

    final spots = await store.load();
    expect(spots.map(values), [values(start), values(hungFlag)]);
  });

  test('saves nothing if one spot fails', () async {
    // The same id twice makes the second spot fail.
    await expectLater(
      store.saveList([start, start]),
      throwsA(isA<DatabaseException>()),
    );
    expect(await store.load(), isEmpty);
  });

  test('hangs ten flags, and keeps them after a restart each time', () async {
    await store.saveList([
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
    await store.saveList([start]);
    await expectLater(
      store.update('nobody', (s) => s.withCode('AB')),
      throwsStateError,
    );
  });

  test('keeps a photo, and replaces it with a new one', () async {
    await store.saveList([start]);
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
    if (version >= 5) {
      await db.execute(
        'ALTER TABLE spots ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute(
        'CREATE TABLE drafts (key TEXT PRIMARY KEY, contents TEXT NOT NULL)',
      );
      await db.insert('drafts', {'key': 'new', 'contents': '{"code":"ZZ"}'});
      await db.insert('map', {
        'details': jsonEncode(map),
        'picture': 'map-1.jpg',
      });
      File('${folder.path}/map-1.jpg').writeAsBytesSync([9]);
    }
    if (version >= 6) {
      await db.execute(
        'CREATE TABLE events (id INTEGER PRIMARY KEY, '
        'opened INTEGER NOT NULL, sent TEXT NOT NULL)',
      );
      await db.insert('events', {'id': 1, 'opened': 1, 'sent': ''});
      for (final table in ['spots', 'map']) {
        await db.execute(
          'ALTER TABLE $table ADD COLUMN event INTEGER NOT NULL DEFAULT 1',
        );
      }
      await db.update('drafts', {'key': 'new 1'});
    }
    await db.setVersion(version);
    await db.close();
    store = openStore();
  }

  for (final version in [1, 2, 3, 4, 5, 6]) {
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

      if (version >= 5) {
        expect((await store.loadMap())!.picture.readAsBytesSync(), [9]);
        expect(await store.loadDraft(newFlagDraft), {'code': 'ZZ'});
      } else {
        expect(await store.loadMap(), isNull);
      }
      // Nobody knows if it was ever sent, so it must not be deleted easily.
      expect((await store.events()).single.isSent, isFalse);

      // The new parts work too.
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
    await store.saveList([start, hungFlag]);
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
    await store.saveList([start]);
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
    await store.saveList([start]);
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
    await store.saveList([hungFlag]);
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
    await store.saveList([start, hungFlag]);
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
    await store.saveList([start, hungFlag]);
    await expectLater(
      store.update(hungFlag.id, (s) => throw Exception('stopped')),
      throwsException,
    );
    expect(await store.history(hungFlag.id), isEmpty);
    expect((await store.load()).map(values), [values(start), values(hungFlag)]);
  });

  test('keeps old photos', () async {
    await store.saveList([start, hungFlag]);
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
    await store.saveList([start, hungFlag]);
    await store.saveMap(map, Uint8List.fromList([1, 2, 3]));
    await store.close();

    store = openStore();
    final saved = (await store.loadMap())!;
    expect(saved.map.toJson(), map.toJson());
    expect(saved.picture.readAsBytesSync(), [1, 2, 3]);
  });

  test('a new map replaces the old one, and the flags stay', () async {
    await store.saveList([start, hungFlag]);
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

  group('a row that can\'t be read', () {
    /// Works on the database directly, as nothing in the app can do this.
    Future<T> inDatabase<T>(Future<T> Function(Database db) action) async {
      await store.close();
      final db = await databaseFactoryFfi.openDatabase(
        '${folder.path}/test.db',
      );
      final result = await action(db);
      await db.close();
      store = openStore();
      return result;
    }

    Future<void> damage(String id, Map<String, Object?> values) => inDatabase(
      (db) => db.update('spots', values, where: 'id = ?', whereArgs: [id]),
    );

    Future<Map<String, Object?>> rowOf(String id) => inDatabase(
      (db) async =>
          (await db.query('spots', where: 'id = ?', whereArgs: [id])).single,
    );

    for (final (what, values) in [
      ('an unknown kind', {'kind': 'tower'}),
      ('an unknown status', {'status': 'lost'}),
      ('damaged extra columns', {'extra': '{"colour":'}),
      ('a text as its place', {'lat': 'here'}),
      ('a name that is no text', {'name': Uint8List(2)}),
    ]) {
      test('with $what hides no other flag', () async {
        await store.saveList([start, hungFlag]);
        await damage(hungFlag.id, values);
        expect((await store.load()).map((s) => s.id), [start.id]);
        final event = (await store.events()).single;
        expect((event.spots.length, event.unreadable), (1, 1));
        expect((await store.addNewFlag(makeNew)).name, 'New-1');
      });
    }

    test('stays as it is when a newer list comes', () async {
      await store.saveList([start, hungFlag]);
      await damage(hungFlag.id, {'kind': 'tower'});
      final before = await rowOf(hungFlag.id);

      // The plan has it, and then it doesn't.
      for (final plan in [
        [start, hungFlag],
        [start],
      ]) {
        final (:merged, :another) = await store.saveList(plan);
        expect(merged!.removed, isEmpty);
        expect((merged.added, another), (0, false));
        expect(await rowOf(hungFlag.id), before);
        expect((await store.events()).single.unreadable, 1);
      }
    });

    test('is counted again when a hidden one is back in the plan', () async {
      await store.saveList([start, hungFlag]);
      await store.hide(hungFlag.id);
      await damage(hungFlag.id, {'kind': 'tower'});
      expect((await store.events()).single.unreadable, 0);
      final before = await rowOf(hungFlag.id);
      await store.saveList([start, hungFlag]);
      expect((await store.events()).single.unreadable, 1);
      expect(await rowOf(hungFlag.id), {...before, 'hidden': 0});
    });

    test('was never sent', () async {
      await store.saveList([start, hungFlag]);
      await damage(hungFlag.id, {'kind': 'tower'});
      expect((await store.events()).single.isSent, isFalse);
      await store.markSent(writeSpots(await store.load()));
      expect((await store.events()).single.isSent, isFalse);
    });

    test('keeps its event, even if it is the only one there', () async {
      await store.saveList([hungFlag]);
      await damage(hungFlag.id, {'kind': 'tower'});
      expect((await store.events()).single.unreadable, 1);
      // Another list must not be mixed with it.
      expect((await store.saveList([start])).another, isTrue);
      expect(await store.events(), hasLength(2));
    });

    test('is not changed by anything, and nothing says it was', () async {
      await store.saveList([start, hungFlag]);
      await damage(hungFlag.id, {'kind': 'tower'});
      final before = await rowOf(hungFlag.id);
      await expectLater(
        store.update(hungFlag.id, (s) => s.withCode('XY')),
        throwsArgumentError,
      );
      await expectLater(store.hide(hungFlag.id), throwsArgumentError);
      expect(await rowOf(hungFlag.id), before);
    });

    test('of a map hides no flags', () async {
      await store.saveList([hungFlag]);
      await store.saveMap(map, Uint8List(1));
      await inDatabase((db) => db.update('map', {'details': '{'}));
      expect((await store.events()).single.name, '');
      expect(await store.load(), hasLength(1));
    });
  });

  group('the files of the database', () {
    test('have everything that is saved', () async {
      await store.saveList([start, hungFlag]);
      final file = (await store.files()).single;
      final copy = await file.copy('${folder.path}/copy.db');
      final other = SpotStore(factory: databaseFactoryFfi, path: copy.path);
      expect((await other.load()).map(values), [
        values(start),
        values(hungFlag),
      ]);
      await other.close();
    });

    test('are there and unchanged when it can\'t be opened', () async {
      final path = '${folder.path}/damaged.db';
      final bytes = List.filled(5000, 7);
      File(path).writeAsBytesSync(bytes);
      final damaged = SpotStore(factory: databaseFactoryFfi, path: path);
      await expectLater(damaged.load(), throwsA(isA<DatabaseException>()));
      // This is there if the phone stopped in the middle of a change.
      File('$path-journal').writeAsBytesSync([1]);
      final files = await damaged.files();
      expect(files.map((f) => f.path), [path, '$path-journal']);
      expect(files.first.readAsBytesSync(), bytes);
    });

    test('never open for writing if the list is damaged', () async {
      await store.saveList([
        for (var n = 0; n < 500; n++)
          Spot(id: 's$n', name: '$n', lat: 52.1, lon: 19.6, note: 'x' * 90),
      ]);
      // The beginning, with the tables, stays good.
      final path = '${folder.path}/damaged.db';
      final bytes = (await store.files()).single.readAsBytesSync();
      bytes.fillRange(bytes.length ~/ 2, bytes.length, 7);
      File(path).writeAsBytesSync(bytes);
      final damaged = SpotStore(factory: databaseFactoryFfi, path: path);
      await expectLater(damaged.load(), throwsA(isA<DatabaseException>()));
      expect(File(path).readAsBytesSync(), bytes);
    });
  });

  group('events', () {
    // Another event, with a flag that has the same name and code.
    const other = Spot(id: 'sother', name: 'S1', lat: 53.1, lon: 20.6);

    Future<List<String>> ids() async => [
      for (final spot in await store.load()) spot.id,
    ];

    test('a list without common ids is a new event, nothing mixes', () async {
      await store.saveList([start, hungFlag]);
      await store.saveMap(map, Uint8List.fromList([1]));
      await store.saveDraft(newFlagDraft, {'code': 'A'});
      final first = (await store.events()).single;

      expect((await store.saveList([other])).another, isTrue);
      expect(await ids(), ['sother']);
      expect(await store.loadMap(), isNull);
      expect(await store.loadDraft(newFlagDraft), isNull);
      await store.saveMap(map, Uint8List.fromList([2]));
      await store.saveDraft(newFlagDraft, {'code': 'B'});
      expect((await store.addNewFlag(makeNew)).name, 'New-1');
      await store.close();

      store = openStore();
      expect(await ids(), hasLength(2), reason: 'the last one stays open');
      await store.openEvent(first.id);
      expect((await store.load()).map(values), [
        values(start),
        values(hungFlag),
      ]);
      expect((await store.loadMap())!.picture.readAsBytesSync(), [1]);
      expect(await store.loadDraft(newFlagDraft), {'code': 'A'});
      expect(pictures(), hasLength(2));
    });

    test('a list of an event that is not open updates and opens it', () async {
      await store.saveList([start]);
      await store.saveList([other]);
      expect((await store.saveList([start, hungFlag])).another, isTrue);
      expect(await ids(), [start.id, hungFlag.id]);
      expect(await store.events(), hasLength(2));
    });

    test('starts a new event, and never more than one empty one', () async {
      await store.saveList([start]);
      final first = (await store.events()).single.id;
      await store.newEvent();
      await store.newEvent();
      expect(await store.load(), isEmpty);
      expect(await store.loadMap(), isNull);
      await store.saveMap(map, Uint8List.fromList([1]));
      expect((await store.events()).map((e) => e.isOpen), [true, false]);
      expect((await store.saveList([other])).another, isFalse);
      expect(await store.loadMap(), isNotNull);
      await store.newEvent();
      await store.openEvent(first);
      expect(await ids(), [start.id]);
      expect(await store.events(), hasLength(2));
    });

    test('a list with flags of two events changes nothing', () async {
      await store.saveList([start]);
      await store.saveList([other]);
      await expectLater(
        store.saveList([start, other]),
        throwsA(isA<SpotsFileException>()),
      );
      expect(await ids(), ['sother']);
      expect(await store.events(), hasLength(2));
    });

    test('a newer list keeps what I did, also in the history', () async {
      await store.saveList([start, other]);
      await store.update(
        other.id,
        (s) => s.withCode('AB').hang(code: 'AB', at: DateTime(2027)),
      );
      final mine = await store.addNewFlag(
        (name) => makeNew(name).hang(code: 'CD', at: DateTime(2027)),
      );
      await store.saveList([other, hungFlag]);
      final now = await store.load();
      expect(now.map((s) => s.id), ['sother', mine.id, hungFlag.id]);
      expect(now.first.code, 'AB');
      // START was not in the plan any more, but it can come back.
      expect(values((await store.history(start.id)).single), values(start));
      await store.saveList([start, other, hungFlag]);
      expect(await ids(), contains(start.id));
    });

    test('knows if the list was sent after the last change', () async {
      Future<bool> isSent() async => (await store.events()).first.isSent;
      await store.saveList([start, hungFlag]);
      expect(await isSent(), isTrue, reason: 'nothing to send yet');
      await store.update(hungFlag.id, (s) => s.withCode('XY'));
      expect(await isSent(), isFalse);
      // A newer list doesn't send my change.
      await store.saveList([start, hungFlag, other]);
      expect(await isSent(), isFalse);
      await store.markSent(writeSpots(await store.load()));
      await store.close();
      store = openStore();
      expect(await isSent(), isTrue);
      await store.saveList([start, hungFlag]);
      expect(await isSent(), isTrue);
      await store.hide(start.id);
      expect(await isSent(), isFalse);
    });

    test('deletes one event completely, and nothing of the other', () async {
      await store.saveList([hungFlag]);
      await store.saveMap(map, Uint8List.fromList([1]));
      await store.savePhoto(hungFlag.id, Uint8List.fromList([1]));
      await store.saveList([other]);
      await store.saveMap(map, Uint8List.fromList([2]));
      await store.savePhoto(other.id, Uint8List.fromList([2]));
      await store.savePhoto(other.id, Uint8List.fromList([3]));
      await store.update(other.id, (s) => s.withCode('AB'));
      await store.saveDraft(other.id, {'code': 'A'});

      await store.deleteEvent((await store.events()).first.id);
      expect((await store.load()).map(values), [values(hungFlag)]);
      expect(await store.loadPhoto(hungFlag.id), [1]);
      expect((await store.loadMap())!.picture.readAsBytesSync(), [1]);
      expect(pictures(), hasLength(1));
      expect(await store.loadPhoto(other.id), isNull);
      expect(await store.history(other.id), isEmpty);
      expect(await store.loadDraft(other.id), isNull);

      // The last one too. Then the same list starts from the beginning.
      await store.deleteEvent((await store.events()).single.id);
      expect(await store.events(), isEmpty);
      expect(await store.load(), isEmpty);
      expect((await store.saveList([other])).another, isFalse);
      expect((await store.load()).map(values), [values(other)]);
    });
  });
}
