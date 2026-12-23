import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'spot.dart';

/// There is already a saved list, and it must not be replaced.
class ListExistsException implements Exception {
  const ListExistsException();
}

/// Keeps the list in a database on the phone.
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
          version: 1,
          // Wait until each change is really written, in case the battery dies.
          onConfigure: (db) => db.execute('PRAGMA synchronous = FULL'),
          onCreate: (db, _) => db.execute('''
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
            )'''),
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

  Future<void> close() async => (await _database).close();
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
