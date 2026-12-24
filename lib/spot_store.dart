import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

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

/// Android can't read a row of more than 2 MB. Our photos are far smaller.
const maxPhotoBytes = 1500000;

/// Keeps the list and the photos in a database on the phone.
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
          version: 2,
          // Wait until each change is really written, in case the battery dies.
          onConfigure: (db) => db.execute('PRAGMA synchronous = FULL'),
          onCreate: (db, _) async {
            await _createSpots(db);
            await _createPhotos(db);
          },
          // Version 1 had no photos. Its list stays as it is.
          onUpgrade: (db, _, _) => _createPhotos(db),
        ),
      );

  /// Every saved spot, in the order of the file. Empty if there is no list.
  Future<List<Spot>> load() async {
    final db = await _database;
    final rows = await db.query('spots', orderBy: 'position');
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
  /// come in between.
  Future<void> update(
    String id,
    Spot Function(Spot spot) change, {
    bool deletePhoto = false,
  }) async {
    final db = await _database;
    await db.transaction((action) async {
      final rows = await action.query(
        'spots',
        where: 'id = ?',
        whereArgs: [id],
      );
      final spot = change(_fromRow(rows.single));
      await action.update(
        'spots',
        _toRow(spot),
        where: 'id = ?',
        whereArgs: [id],
      );
      if (deletePhoto) {
        await action.delete('photos', where: 'spot_id = ?', whereArgs: [id]);
      }
    });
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

  /// Saves the photo of a spot, instead of an older one.
  Future<void> savePhoto(String id, Uint8List jpeg) async {
    if (jpeg.length > maxPhotoBytes) throw const PhotoTooLargeException();
    final db = await _database;
    await db.transaction((action) async {
      await action.insert('photos', {
        'spot_id': id,
        'jpeg': jpeg,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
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
  extra: Map<String, String>.from(jsonDecode(row['extra'] as String) as Map),
);
