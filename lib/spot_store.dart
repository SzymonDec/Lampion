import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import 'event_map.dart';
import 'spot.dart';

/// There is already a saved list, and it must not be replaced.
class ListExistsException implements Exception {
  const ListExistsException();
}

/// The photo is too large for the database to give it back.
class PhotoTooLargeException implements Exception {
  const PhotoTooLargeException();

  @override
  String toString() => 'The photo is too large.';
}

/// The saved map, and the file with its picture.
typedef SavedMap = ({EventMap map, File picture});

/// Android can't read a row of more than 2 MB. Our photos are far smaller.
const maxPhotoBytes = 1500000;

/// The draft of a flag that is not in the list yet.
const newFlagDraft = 'new';

/// Keeps the list and the photos in a database on the phone. The map picture is
/// a file next to it, because it is too large for the database.
class SpotStore {
  /// Tests give their own [factory] and [path], to use a database on the
  /// laptop.
  SpotStore({this._factory, this._path = 'lampion.db'});

  final DatabaseFactory? _factory;
  final String _path;

  /// Opened the first time it is needed, and then kept open.
  late final Future<Database> _database = (_factory ?? databaseFactory)
      .openDatabase(
        _path,
        options: OpenDatabaseOptions(
          version: 5,
          // Wait until each change is really written, in case the battery dies.
          onConfigure: (db) => db.execute('PRAGMA synchronous = FULL'),
          onCreate: (db, _) async {
            await _createSpots(db);
            await _createPhotos(db);
            await _addMap(db);
            await _addHistory(db);
            await _addDrafts(db);
          },
          // Version 1 had no photos, version 2 no map, version 3 no history
          // and version 4 no drafts. The list and the photos stay as they are.
          onUpgrade: (db, old, _) async {
            if (old < 2) await _createPhotos(db);
            if (old < 3) await _addMap(db);
            if (old < 4) await _addHistory(db);
            if (old < 5) await _addDrafts(db);
          },
        ),
      );

  /// Every saved spot, in the order of the file. Empty if there is no list.
  /// Flags that were hidden with [hide] are left out.
  Future<List<Spot>> load() async {
    final db = await _database;
    final rows = await db.query(
      'spots',
      where: 'hidden = 0',
      orderBy: 'position',
    );
    return [for (final row in rows) _fromRow(row)];
  }

  /// Saves a list from a file. Either every spot is saved, or none.
  ///
  /// Throws a [ListExistsException] if there is a list already.
  Future<void> saveNewList(List<Spot> spots) async {
    final db = await _database;
    await db.transaction((change) async {
      final saved = await change.query('spots', columns: ['id'], limit: 1);
      if (saved.isNotEmpty) throw const ListExistsException();
      for (final spot in spots) {
        await change.insert('spots', _toRow(spot));
      }
    });
  }

  /// Changes one spot, for example `update(id, (s) => s.withCode('AB'))`.
  ///
  /// It reads the spot, changes it and saves it as one action, so nothing can
  /// come in between. What the spot was before goes to the history, and with
  /// [removePhoto] its photo too. Nothing is really erased.
  ///
  /// [removeDraft] is the draft that this change finishes.
  Future<void> update(
    String id,
    Spot Function(Spot spot) change, {
    bool removePhoto = false,
    String? removeDraft,
  }) async {
    final db = await _database;
    await db.transaction((action) async {
      final rows = await action.query(
        'spots',
        where: 'id = ?',
        whereArgs: [id],
      );
      final before = _fromRow(rows.single);
      final after = change(before);
      if (!identical(after, before)) {
        await _writeHistory(action, before);
        await action.update(
          'spots',
          _toRow(after),
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      if (removePhoto) await _movePhotoToHistory(action, id);
      if (removeDraft != null) await _deleteDraft(action, removeDraft);
    });
  }

  /// Adds a flag that [make] builds from its name, New-1, New-2 and so on.
  /// The draft of this flag is finished, so it goes away in the same action.
  Future<Spot> addNewFlag(Spot Function(String name) make) async {
    final db = await _database;
    return db.transaction((action) async {
      // Hidden flags count too, so that a name is never used twice.
      final rows = await action.query('spots', columns: ['name']);
      final flag = make(
        nextNewName([for (final row in rows) row['name'] as String]),
      );
      await action.insert('spots', _toRow(flag));
      await _deleteDraft(action, newFlagDraft);
      return flag;
    });
  }

  /// Hides a flag that was added by mistake. It stays in the database.
  Future<void> hide(String id) async {
    final db = await _database;
    await db.transaction((action) async {
      final rows = await action.query(
        'spots',
        where: 'id = ?',
        whereArgs: [id],
      );
      await _writeHistory(action, _fromRow(rows.single));
      await action.update(
        'spots',
        {'hidden': 1},
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  Future<void> _writeHistory(Transaction action, Spot before) =>
      action.insert('history', {
        'spot_id': before.id,
        'changed_at': timeWithOffset(DateTime.now()),
        'before': jsonEncode(_toRow(before)),
      });

  /// What the user typed but didn't save yet, or null. [key] is the id of a
  /// flag, or [newFlagDraft].
  Future<Map<String, Object?>?> loadDraft(String key) async {
    final db = await _database;
    final rows = await db.query('drafts', where: 'key = ?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    return (jsonDecode(rows.single['contents'] as String) as Map).cast();
  }

  /// Saves a draft instead of the older one. Null removes it.
  Future<void> saveDraft(String key, Map<String, Object?>? contents) async {
    final db = await _database;
    await db.transaction((action) async {
      await _deleteDraft(action, key);
      if (contents == null) return;
      await action.insert('drafts', {
        'key': key,
        'contents': jsonEncode(contents),
      });
    });
  }

  Future<void> _deleteDraft(Transaction action, String key) =>
      action.delete('drafts', where: 'key = ?', whereArgs: [key]);

  /// What a spot was before each change, the oldest first.
  Future<List<Spot>> history(String id) async {
    final db = await _database;
    final rows = await db.query(
      'history',
      where: 'spot_id = ?',
      whereArgs: [id],
      orderBy: 'number',
    );
    return [
      for (final row in rows)
        _fromRow((jsonDecode(row['before'] as String) as Map).cast()),
    ];
  }

  Future<void> _movePhotoToHistory(Transaction action, String id) async {
    await action.execute(
      'INSERT INTO old_photos (spot_id, changed_at, jpeg) '
      'SELECT spot_id, ?, jpeg FROM photos WHERE spot_id = ?',
      [timeWithOffset(DateTime.now()), id],
    );
    await action.delete('photos', where: 'spot_id = ?', whereArgs: [id]);
  }

  /// The photo of a spot, or null.
  Future<Uint8List?> loadPhoto(String id) async {
    final db = await _database;
    final rows = await db.query(
      'photos',
      columns: ['jpeg'],
      where: 'spot_id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : rows.single['jpeg'] as Uint8List;
  }

  /// Saves the photo of a spot. An older one goes to the history.
  Future<void> savePhoto(String id, Uint8List jpeg) async {
    if (jpeg.length > maxPhotoBytes) throw const PhotoTooLargeException();
    final db = await _database;
    await db.transaction((action) async {
      await _movePhotoToHistory(action, id);
      await action.insert('photos', {'spot_id': id, 'jpeg': jpeg});
      await action.delete('photo_started');
    });
  }

  /// Remembers which spot the camera was opened for. Android may close
  /// Lampion while the camera is open, and then we still know it afterwards.
  Future<void> startPhoto(String id) async {
    final db = await _database;
    await db.transaction((action) async {
      await action.delete('photo_started');
      await action.insert('photo_started', {'spot_id': id});
    });
  }

  /// The spot from [startPhoto], if its photo was never saved or cancelled.
  Future<String?> startedPhoto() async {
    final db = await _database;
    final rows = await db.query('photo_started');
    return rows.isEmpty ? null : rows.first['spot_id'] as String;
  }

  Future<void> cancelPhoto() async {
    await (await _database).delete('photo_started');
  }

  /// The saved map, or null if there is none.
  Future<SavedMap?> loadMap() async {
    final db = await _database;
    final rows = await db.query('map');
    if (rows.isEmpty) return null;
    final details = jsonDecode(rows.single['details'] as String) as Map;
    final picture = _nextToDatabase(db, rows.single['picture'] as String);
    if (!await picture.exists()) {
      throw FileSystemException('The map picture is gone', picture.path);
    }
    return (map: EventMap.fromJson(details.cast()), picture: picture);
  }

  /// Saves a map instead of the old one. The flags don't change.
  ///
  /// The new picture is written completely before we switch to it. If the
  /// phone stops halfway, the old map is still there.
  Future<void> saveMap(EventMap map, Uint8List jpeg) async {
    final db = await _database;
    final name = 'map-${DateTime.now().microsecondsSinceEpoch}.jpg';
    await _nextToDatabase(db, name).writeAsBytes(jpeg, flush: true);
    await db.transaction((action) async {
      await action.delete('map');
      await action.insert('map', {'details': jsonEncode(map), 'picture': name});
    });
    await _deleteOldPictures(db, keep: name);
  }

  Future<void> _deleteOldPictures(Database db, {required String keep}) async {
    try {
      await for (final file in File(db.path).parent.list()) {
        final name = file.uri.pathSegments.last;
        final isPicture = RegExp(r'^map-\d+\.jpg$').hasMatch(name);
        if (file is File && isPicture && name != keep) await file.delete();
      }
    } on FileSystemException {
      // The new map is saved. We try again when the next map is opened.
    }
  }

  File _nextToDatabase(Database db, String name) =>
      File('${File(db.path).parent.path}/$name');

  Future<void> close() async => (await _database).close();
}

Future<void> _createSpots(Database db) => db.execute('''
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

Future<void> _createPhotos(Database db) async {
  await db.execute(
    'CREATE TABLE photos (spot_id TEXT PRIMARY KEY, jpeg BLOB NOT NULL)',
  );
  await db.execute('CREATE TABLE photo_started (spot_id TEXT NOT NULL)');
}

/// New in version 3: the map, and the place where the user moved a flag.
Future<void> _addMap(Database db) async {
  await db.execute('ALTER TABLE spots ADD COLUMN moved_lat REAL');
  await db.execute('ALTER TABLE spots ADD COLUMN moved_lon REAL');
  await db.execute(
    'CREATE TABLE map (details TEXT NOT NULL, picture TEXT NOT NULL)',
  );
}

/// New in version 4: what spots and photos were before they were changed.
Future<void> _addHistory(Database db) async {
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

/// New in version 5: text that is not finished yet, and flags that are hidden
/// because they were added by mistake.
Future<void> _addDrafts(Database db) async {
  await db.execute(
    'ALTER TABLE spots ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0',
  );
  await db.execute(
    'CREATE TABLE drafts (key TEXT PRIMARY KEY, contents TEXT NOT NULL)',
  );
}

Map<String, Object?> _toRow(Spot spot) => {
  'id': spot.id,
  'name': spot.name,
  'code': spot.code,
  'kind': spot.kind.name,
  'person': spot.person,
  'status': spot.status.name,
  'lat': spot.lat,
  'lon': spot.lon,
  'note': spot.note,
  'hung_lat': spot.hungLat,
  'hung_lon': spot.hungLon,
  'accuracy': spot.accuracy,
  'hung_at': spot.hungAt,
  'moved_lat': spot.movedLat,
  'moved_lon': spot.movedLon,
  'extra': jsonEncode(spot.extra),
};

Spot _fromRow(Map<String, Object?> row) => Spot(
  id: row['id'] as String,
  name: row['name'] as String,
  code: row['code'] as String,
  kind: Kind.values.byName(row['kind'] as String),
  person: row['person'] as String,
  status: Status.values.byName(row['status'] as String),
  lat: row['lat'] as double,
  lon: row['lon'] as double,
  note: row['note'] as String,
  hungLat: row['hung_lat'] as double?,
  hungLon: row['hung_lon'] as double?,
  accuracy: row['accuracy'] as double?,
  hungAt: row['hung_at'] as String,
  movedLat: row['moved_lat'] as double?,
  movedLon: row['moved_lon'] as double?,
  extra: Map<String, String>.from(jsonDecode(row['extra'] as String) as Map),
);
