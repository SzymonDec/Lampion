import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../core/changes.dart';
import '../core/event_map.dart';
import '../core/merge.dart';
import '../core/spot.dart';
import '../core/spots_csv.dart';
import '../core/texts.dart';

/// The photo is too large for the database to give it back.
class PhotoTooLargeException implements Exception {
  const PhotoTooLargeException();

  @override
  String toString() => 'The photo is too large.';
}

/// The saved map, and the file with its picture.
typedef SavedMap = ({EventMap map, File picture});

/// One event on this phone. [isSent] is true if nothing has changed since the
/// list was sent, or since it was opened. [unreadable] is how many flags are
/// saved but can't be shown. [eventId] is its permanent id from the laptop, or
/// empty if no file has told us.
typedef SavedEvent = ({
  int id,
  String eventId,
  String name,
  List<Spot> spots,
  int unreadable,
  bool isOpen,
  bool isSent,
});

/// What happened to a list from a file: [merged] with the event it belongs
/// to, and if that is [another] event than the one that was open. [merged] is
/// null if the list is older than what we have. Then nothing was changed.
typedef SavedList = ({Merged? merged, bool another});

/// What the laptop needs from this phone: the name of its [log], and every
/// change. Empty if this event has no log, see [SpotStore.saveList].
typedef SavedLog = ({String eventId, String log, List<Change> changes});

/// Android can't read a row of more than 2 MB. Our photos are far smaller.
const maxPhotoBytes = 1500000;

/// The draft of a flag that is not in the list yet.
const newFlagDraft = 'new';

/// Where the name of the user is kept, and the hidden name of this phone.
const senderDraft = 'sender';

/// Keeps the list and the photos in a database on the phone. The map picture is
/// a file next to it, because it is too large for the database.
///
/// There can be several events. One of them is open, and every function works
/// on that one, unless it says something else.
class SpotStore {
  /// Tests give their own [factory] and [path], to use a database on the
  /// laptop.
  SpotStore({this._factory, this._path = 'lampion.db'});

  final DatabaseFactory? _factory;
  final String _path;

  late final DatabaseFactory _databases = _factory ?? databaseFactory;

  /// Opened the first time it is needed, and then kept open.
  late final Future<Database> _database = _open();

  Future<Database> _open() async {
    await _stopIfDamaged();
    return _databases.openDatabase(
      _path,
      options: OpenDatabaseOptions(
        version: 7,
        // Wait until each change is really written, in case the battery dies.
        onConfigure: (db) => db.execute('PRAGMA synchronous = FULL'),
        onCreate: (db, _) async {
          await _createSpots(db);
          await _createPhotos(db);
          await _addMap(db);
          await _addHistory(db);
          await _addDrafts(db);
          await _addEvents(db);
          await _addChanges(db);
        },
        // Version 1 had no photos, version 2 no map, version 3 no history,
        // version 4 no drafts, version 5 only one event and version 6 no
        // changes. The list and the photos stay as they are.
        onUpgrade: (db, old, _) async {
          if (old < 2) await _createPhotos(db);
          if (old < 3) await _addMap(db);
          if (old < 4) await _addHistory(db);
          if (old < 5) await _addDrafts(db);
          if (old < 6) await _addEvents(db);
          if (old < 7) await _addChanges(db);
        },
      ),
    );
  }

  /// Android deletes a damaged database when it is opened in the normal way.
  /// So we look at it first without the right to write, and stop here if it is
  /// damaged. Then the file stays, and [files] can still send it.
  Future<void> _stopIfDamaged() async {
    if (!await _databases.databaseExists(_path)) return;
    try {
      final db = await _databases.openDatabase(
        _path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      try {
        await db.query('spots');
      } finally {
        await db.close();
      }
    } catch (e) {
      // 11 is "damaged" and 26 is "not a database". Anything else, such as a
      // change that was cut off, is repaired when we open it normally.
      final code = e is DatabaseException ? (e.getResultCode() ?? 0) & 0xff : 0;
      if (code == 11 || code == 26) rethrow;
    }
  }

  /// The files of the database as they are on the phone. This works even if
  /// the database can't be opened. The last changes may be in a second file.
  Future<List<File>> files() async {
    final path = File(_path).isAbsolute
        ? _path
        : '${await _databases.getDatabasesPath()}/$_path';
    return [
      File(path),
      for (final end in ['-journal', '-wal'])
        if (await File('$path$end').exists()) File('$path$end'),
    ];
  }

  /// Every saved spot, in the order of the file. Empty if there is no list.
  /// Flags that were hidden with [hide] are left out, and so are rows that
  /// can't be read. [events] says how many those are.
  Future<List<Spot>> load() async {
    final db = await _database;
    return (await _load(db, await _openEvent(db))).spots;
  }

  Future<({List<Spot> spots, int unreadable})> _load(
    DatabaseExecutor db,
    int event,
  ) async {
    final rows = await db.query(
      'spots',
      where: 'hidden = 0 AND event = ?',
      whereArgs: [event],
      orderBy: 'position',
    );
    final spots = [for (final row in rows) ?_tryFromRow(row)];
    return (spots: spots, unreadable: rows.length - spots.length);
  }

  /// Saves a list from a file. Either every spot is saved, or none.
  ///
  /// The hidden ids tell which event it belongs to, or [eventId] if all flags
  /// are new. That event is updated and opened. If no event knows any of them,
  /// this is a new event.
  ///
  /// [seen] says which changes are in the list, see docs/event-format.md. With
  /// the first such list this phone starts to write down its own changes. If
  /// [seen] is null, the file is older, and we compare the lists.
  Future<SavedList> saveList(
    List<Spot> plan, {
    String eventId = '',
    Map<String, int>? seen,
  }) async {
    final db = await _database;
    return db.transaction((action) async {
      final ids = {for (final spot in plan) spot.id};
      final rows = await action.query('spots', orderBy: 'position');
      final known = {
        for (final row in rows)
          if (ids.contains(row['id'])) row['event'] as int,
      };
      if (known.length > 1) throw const SpotsFileException(Texts.twoEvents);
      if (known.isEmpty && eventId.isNotEmpty) {
        final same = await action.query(
          'events',
          where: 'event_id = ?',
          whereArgs: [eventId],
        );
        known.addAll([for (final row in same) row['id'] as int]);
      }

      final before = await _openEvent(action);
      final isEmpty = !rows.any((row) => row['event'] == before);
      final int event;
      if (known.isNotEmpty) {
        event = known.single;
      } else if (isEmpty) {
        event = before;
      } else {
        event = await action.insert('events', {'opened': 0, 'sent': ''});
      }
      await _setOpen(action, event);

      // Hidden spots count too: a spot that is in the plan again comes back.
      final old = [
        for (final row in rows)
          if (row['event'] == event) row,
      ];
      // A row that can't be read stays as it is, and the plan doesn't replace
      // it, because it may have a code and a time that are nowhere else.
      final unreadable = {
        for (final row in old)
          if (_tryFromRow(row) == null) row['id'],
      };
      for (final id in ids.where(unreadable.contains)) {
        await _change(action, id, {'hidden': 0});
      }
      final about = await _about(action, event);
      final log = about['log'] as String;
      final goesOn = seen != null && log != '' && about['event_id'] == eventId;
      if (goesOn && isOlder(seen, _seen(about))) {
        return (merged: null, another: event != before);
      }

      final waiting = goesOn
          ? waitingParts(await _changes(action, event), seen[log] ?? 0)
          : null;
      final wasSent =
          old.isEmpty ||
          (waiting?.isEmpty ?? false) || // the laptop has it all
          await _isSent(action, event);
      final merged = mergeLists(
        [
          for (final row in old)
            if (row['hidden'] == 0 || ids.contains(row['id']))
              ?_tryFromRow(row),
        ],
        [
          for (final spot in plan)
            if (!unreadable.contains(spot.id)) spot,
        ],
        waiting: waiting,
      );
      final oldById = {for (final row in old) row['id']: row};
      for (final spot in merged.spots) {
        final row = {..._toRow(spot), 'event': event, 'hidden': 0};
        final was = oldById[spot.id];
        if (was == null) {
          await action.insert('spots', row);
        } else if (row.entries.any((e) => was[e.key] != e.value)) {
          await _writeHistory(action, _fromRow(was));
          await _change(action, spot.id, row);
        }
      }
      for (final spot in merged.removed) {
        await _hide(action, spot);
      }

      if (seen != null) {
        await action.update(
          'events',
          {
            'event_id': eventId,
            'seen': jsonEncode(seen),
            if (!goesOn) 'log': newLog(),
          },
          where: 'id = ?',
          whereArgs: [event],
        );
      }
      if (!goesOn) {
        final planned = {for (final spot in plan) spot.id: spot};
        if (seen != null) {
          // The log starts here, with what this list doesn't have.
          await action.delete(
            'changes',
            where: 'event = ?',
            whereArgs: [event],
          );
        }
        await _writeChange(action, event, {
          for (final spot in merged.spots)
            ...seen != null
                ? difference(planned[spot.id], spot)
                : _brought(oldById[spot.id], spot),
        });
      }
      if (wasSent) {
        await _setSent(
          action,
          event,
          writeSpots((await _load(action, event)).spots),
        );
      }
      return (merged: merged, another: event != before);
    });
  }

  /// What a list without `seen`, for example from another phone, has brought
  /// for one [spot]: a new flag, or who has hung it. The laptop may not know.
  Map<String, Object?> _brought(Map<String, Object?>? row, Spot spot) {
    if (row == null || row['hidden'] != 0) return difference(null, spot);
    return difference(_fromRow(row), spot)
      ..removeWhere((part, _) => part != partName(spot.id, hungPart));
  }

  Future<void> _change(
    Transaction action,
    String id,
    Map<String, Object?> values,
  ) => action.update('spots', values, where: 'id = ?', whereArgs: [id]);

  /// Changes one spot, for example `update(id, (s) => s.withCode('AB'))`.
  ///
  /// It reads the spot, changes it and saves it as one action, so nothing can
  /// come in between. What the spot was before goes to the history, and with
  /// [removePhoto] its photo too. Nothing is really erased.
  ///
  /// [removeDraft] is the draft that this change finishes. Gives back the spot
  /// as it is saved now.
  Future<Spot> update(
    String id,
    Spot Function(Spot spot) change, {
    bool removePhoto = false,
    String? removeDraft,
  }) async {
    final db = await _database;
    return db.transaction((action) async {
      final rows = await action.query(
        'spots',
        where: 'id = ?',
        whereArgs: [id],
      );
      final before = _fromRow(rows.single);
      final after = change(before);
      if (!identical(after, before)) {
        await _writeHistory(action, before);
        await _change(action, id, _toRow(after));
        final event = rows.single['event'] as int;
        await _writeChange(action, event, difference(before, after));
      }
      if (removePhoto) await _movePhotoToHistory(action, id);
      if (removeDraft != null) await _deleteDraft(action, removeDraft);
      return after;
    });
  }

  /// Adds a flag that [make] builds from its name, New-1, New-2 and so on.
  /// The draft of this flag is finished, so it goes away in the same action.
  Future<Spot> addNewFlag(Spot Function(String name) make) async {
    final db = await _database;
    return db.transaction((action) async {
      // Hidden flags count too, so that a name is never used twice.
      final event = await _openEvent(action);
      final rows = await action.query(
        'spots',
        columns: ['name'],
        where: 'event = ?',
        whereArgs: [event],
      );
      final flag = make(
        nextNewName([for (final row in rows) '${row['name']}']),
      );
      await action.insert('spots', {..._toRow(flag), 'event': event});
      await _writeChange(action, event, difference(null, flag));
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
      final flag = _fromRow(rows.single);
      await _hide(action, flag);
      final event = rows.single['event'] as int;
      await _writeChange(action, event, difference(flag, null));
    });
  }

  Future<void> _hide(Transaction action, Spot spot) async {
    await _writeHistory(action, spot);
    await _change(action, spot.id, {'hidden': 1});
  }

  Future<void> _writeHistory(Transaction action, Spot before) =>
      action.insert('history', {
        'spot_id': before.id,
        'changed_at': timeWithOffset(DateTime.now()),
        'before': jsonEncode(_toRow(before)),
      });

  // ---------- What was done on this phone ----------

  Future<Map<String, Object?>> _about(DatabaseExecutor db, int event) async =>
      (await db.query('events', where: 'id = ?', whereArgs: [event])).single;

  /// Which changes of every log the plan of this event has.
  Map<String, int> _seen(Map<String, Object?> about) =>
      (jsonDecode(about['seen'] as String) as Map).cast();

  /// Adds a change at the end of the log. Always in the same action as the
  /// change itself, so that one is never there without the other.
  Future<void> _writeChange(
    Transaction action,
    int event,
    Map<String, Object?> set,
  ) async {
    final about = await _about(action, event);
    if (about['log'] == '' || set.isEmpty) return;
    await action.insert('changes', {
      'event': event,
      'n': (await _changes(action, event)).length + 1,
      'at': timeWithOffset(DateTime.now()),
      'by_name': '',
      'seen': jsonEncode({..._seen(about)}..remove(about['log'])),
      'parts': jsonEncode(set),
    });
  }

  Future<List<Change>> _changes(DatabaseExecutor db, int event) async => [
    for (final row in await db.query(
      'changes',
      where: 'event = ?',
      whereArgs: [event],
      orderBy: 'n',
    ))
      (
        n: row['n'] as int,
        at: row['at'] as String,
        by: row['by_name'] as String,
        seen: _seen(row),
        set: (jsonDecode(row['parts'] as String) as Map).cast(),
      ),
  ];

  /// The log of an event. The changes that have no name yet get [name], and
  /// keep it, because what was sent once never changes.
  Future<SavedLog> loadLog(int event, String name) async {
    final db = await _database;
    return db.transaction((action) async {
      await action.update(
        'changes',
        {'by_name': name},
        where: "event = ? AND by_name = ''",
        whereArgs: [event],
      );
      final about = await _about(action, event);
      return (
        eventId: about['event_id'] as String,
        log: about['log'] as String,
        changes: await _changes(action, event),
      );
    });
  }

  /// What the user typed but didn't save yet, or null. [key] is the id of a
  /// flag, or [newFlagDraft].
  Future<Map<String, Object?>?> loadDraft(String key) async {
    final db = await _database;
    final rows = await db.query(
      'drafts',
      where: 'key = ?',
      whereArgs: [await _draftKey(db, key)],
    );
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
        'key': await _draftKey(action, key),
        'contents': jsonEncode(contents),
      });
    });
  }

  Future<void> _deleteDraft(Transaction action, String key) async =>
      action.delete(
        'drafts',
        where: 'key = ?',
        whereArgs: [await _draftKey(action, key)],
      );

  /// Each event has its own draft of a new flag.
  Future<String> _draftKey(DatabaseExecutor db, String key) async =>
      key == newFlagDraft ? '$key ${await _openEvent(db)}' : key;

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
    final rows = await _mapOf(db, await _openEvent(db));
    if (rows.isEmpty) return null;
    final details = jsonDecode(rows.single['details'] as String) as Map;
    final picture = _nextToDatabase(db, rows.single['picture'] as String);
    if (!await picture.exists()) {
      throw FileSystemException('The map picture is gone', picture.path);
    }
    return (map: EventMap.fromJson(details.cast()), picture: picture);
  }

  Future<List<Map<String, Object?>>> _mapOf(DatabaseExecutor db, int event) =>
      db.query('map', where: 'event = ?', whereArgs: [event]);

  /// Saves a map instead of the old one. The flags don't change.
  ///
  /// The new picture is written completely before we switch to it. If the
  /// phone stops halfway, the old map is still there. An event that has no
  /// [eventId] yet gets the one from this file.
  Future<void> saveMap(
    EventMap map,
    Uint8List jpeg, {
    String eventId = '',
  }) async {
    final db = await _database;
    final name = 'map-${DateTime.now().microsecondsSinceEpoch}.jpg';
    await _nextToDatabase(db, name).writeAsBytes(jpeg, flush: true);
    await db.transaction((action) async {
      final event = await _openEvent(action);
      await action.delete('map', where: 'event = ?', whereArgs: [event]);
      await action.insert('map', {
        'event': event,
        'details': jsonEncode(map),
        'picture': name,
      });
      await action.update(
        'events',
        {'event_id': eventId},
        where: "id = ? AND event_id = ''",
        whereArgs: [event],
      );
    });
    await _deleteOldPictures(db);
  }

  /// Deletes the map pictures that no event uses.
  Future<void> _deleteOldPictures(Database db) async {
    final used = {
      for (final row in await db.query('map')) row['picture'] as String,
    };
    try {
      await for (final file in File(db.path).parent.list()) {
        final name = file.uri.pathSegments.last;
        final isPicture = RegExp(r'^map-\d+\.jpg$').hasMatch(name);
        if (file is File && isPicture && !used.contains(name)) {
          await file.delete();
        }
      }
    } on FileSystemException {
      // The new map is saved. We try again when the next map is opened.
    }
  }

  File _nextToDatabase(Database db, String name) =>
      File('${File(db.path).parent.path}/$name');

  // ---------- Events ----------

  /// The open event is the one that was opened last. There is always one, but
  /// it may be empty.
  Future<int> _openEvent(DatabaseExecutor db) async {
    final rows = await db.query('events', orderBy: 'opened DESC', limit: 1);
    return rows.single['id'] as int;
  }

  Future<void> _setOpen(DatabaseExecutor db, int event) => db.execute(
    'UPDATE events SET opened = (SELECT MAX(opened) + 1 FROM events) '
    'WHERE id = ?',
    [event],
  );

  /// Every event with something in it, the open one first.
  Future<List<SavedEvent>> events() async {
    final db = await _database;
    final open = await _openEvent(db);
    final events = <SavedEvent>[];
    for (final row in await db.query('events', orderBy: 'opened DESC')) {
      final id = row['id'] as int;
      final (:spots, :unreadable) = await _load(db, id);
      final map = (await _mapOf(db, id)).firstOrNull;
      if (spots.isEmpty && unreadable == 0 && map == null) continue;
      events.add((
        id: id,
        eventId: row['event_id'] as String,
        name: map == null ? '' : _mapName(map),
        spots: spots,
        unreadable: unreadable,
        isOpen: id == open,
        isSent: await _isSent(db, id),
      ));
    }
    return events;
  }

  Future<void> openEvent(int id) async => _setOpen(await _database, id);

  /// Opens an event with nothing in it. The other events stay as they are.
  Future<void> newEvent() async {
    final db = await _database;
    await db.transaction((action) async {
      final empty = await action.query(
        'events',
        where:
            'id NOT IN (SELECT event FROM spots) '
            'AND id NOT IN (SELECT event FROM map)',
        limit: 1,
      );
      final id = empty.isEmpty
          ? await action.insert('events', {'opened': 0, 'sent': ''})
          : empty.single['id'] as int;
      await action.update('events', _nothing, where: 'id = ?', whereArgs: [id]);
      await _setOpen(action, id);
    });
  }

  /// Remembers that the open event was sent as [file].
  Future<void> markSent(Uint8List file) async {
    final db = await _database;
    await _setSent(db, await _openEvent(db), file);
  }

  Future<void> _setSent(DatabaseExecutor db, int event, Uint8List file) =>
      db.update(
        'events',
        {'sent': utf8.decode(file)},
        where: 'id = ?',
        whereArgs: [event],
      );

  /// Never true if a row can't be read, because that row was not sent.
  Future<bool> _isSent(DatabaseExecutor db, int event) async {
    final rows = await db.query('events', where: 'id = ?', whereArgs: [event]);
    final (:spots, :unreadable) = await _load(db, event);
    return unreadable == 0 &&
        rows.single['sent'] == utf8.decode(writeSpots(spots));
  }

  /// Really deletes an event: its flags, their history, photos and the map.
  Future<void> deleteEvent(int id) async {
    final db = await _database;
    await db.transaction((action) async {
      const itsSpots = '(SELECT id FROM spots WHERE event = ?)';
      for (final (table, column) in [
        ('photos', 'spot_id'),
        ('old_photos', 'spot_id'),
        ('photo_started', 'spot_id'),
        ('history', 'spot_id'),
        ('drafts', 'key'),
      ]) {
        await action.delete(
          table,
          where: '$column IN $itsSpots',
          whereArgs: [id],
        );
      }
      await action.delete(
        'drafts',
        where: 'key = ?',
        whereArgs: ['$newFlagDraft $id'],
      );
      for (final table in ['spots', 'map', 'changes']) {
        await action.delete(table, where: 'event = ?', whereArgs: [id]);
      }
      // An empty event stays, so that there is always one to open.
      await action.update(
        'events',
        {'opened': 0, ..._nothing},
        where: 'id = ?',
        whereArgs: [id],
      );
    });
    await _deleteOldPictures(db);
  }

  Future<void> close() async => (await _database).close();
}

/// An event that nobody has told us anything about.
const _nothing = {'sent': '', 'event_id': '', 'log': '', 'seen': '{}'};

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

/// New in version 6: more than one event. Everything that was on the phone
/// belongs to event 1.
Future<void> _addEvents(Database db) async {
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
  await db.update(
    'drafts',
    {'key': '$newFlagDraft 1'},
    where: 'key = ?',
    whereArgs: [newFlagDraft],
  );
}

/// New in version 7: the permanent id of an event, and what was done on this
/// phone. [log] is the name of that list of changes, and `seen` says which
/// changes of the others the plan has.
Future<void> _addChanges(Database db) async {
  for (final column in [
    "event_id TEXT NOT NULL DEFAULT ''",
    "log TEXT NOT NULL DEFAULT ''",
    "seen TEXT NOT NULL DEFAULT '{}'",
  ]) {
    await db.execute('ALTER TABLE events ADD COLUMN $column');
  }
  await db.execute('''
    CREATE TABLE changes (
      event INTEGER NOT NULL,
      n INTEGER NOT NULL,
      at TEXT NOT NULL,
      by_name TEXT NOT NULL,
      seen TEXT NOT NULL,
      parts TEXT NOT NULL,
      PRIMARY KEY (event, n)
    )''');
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

/// The name of a saved map. A damaged map must not hide the flags.
String _mapName(Map<String, Object?> row) {
  try {
    return (jsonDecode(row['details'] as String) as Map)['name'] as String;
  } catch (e) {
    debugPrint('Could not read the name of the map: $e');
    return '';
  }
}

/// The spot in a [row], or null if the row can't be read.
Spot? _tryFromRow(Map<String, Object?> row) {
  try {
    return _fromRow(row);
  } catch (e) {
    debugPrint('Could not read a saved flag: $e');
    return null;
  }
}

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
