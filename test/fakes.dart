import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:lampion/camera.dart';
import 'package:lampion/event_map.dart';
import 'package:lampion/gps.dart';
import 'package:lampion/spot.dart';
import 'package:lampion/spot_store.dart';

/// Stands in for the database, which has its own tests.
class FakeStore implements SpotStore {
  List<Spot> saved = [];
  Map<String, Uint8List> photos = {};
  Map<String, Map<String, Object?>> drafts = {};
  List<Spot> hidden = [];
  String? started;
  SavedMap? map;
  bool mapFails = false;
  bool loadFails = false;
  bool saveFails = false;

  void _save() {
    if (saveFails) throw Exception('phone is full');
  }

  @override
  Future<List<Spot>> load() async =>
      loadFails ? throw Exception('broken') : saved;

  @override
  Future<void> saveNewList(List<Spot> spots) async {
    _save();
    if (saved.isNotEmpty) throw const ListExistsException();
    saved = spots;
  }

  @override
  Future<void> update(
    String id,
    Spot Function(Spot spot) change, {
    bool removePhoto = false,
    String? removeDraft,
  }) async {
    _save();
    saved = [for (final s in saved) s.id == id ? change(s) : s];
    if (removePhoto) photos.remove(id);
    drafts.remove(removeDraft);
  }

  @override
  Future<Spot> addNewFlag(Spot Function(String name) make) async {
    _save();
    final flag = make(nextNewName([...saved, ...hidden].map((s) => s.name)));
    saved = [...saved, flag];
    drafts.remove(newFlagDraft);
    return flag;
  }

  @override
  Future<void> hide(String id) async {
    _save();
    hidden.add(saved.firstWhere((s) => s.id == id));
    saved = [
      for (final s in saved)
        if (s.id != id) s,
    ];
  }

  @override
  Future<Map<String, Object?>?> loadDraft(String key) async => drafts[key];

  @override
  Future<void> saveDraft(String key, Map<String, Object?>? contents) async {
    _save();
    if (contents == null) {
      drafts.remove(key);
    } else {
      // Written and read as text, as the real database does.
      drafts[key] = (jsonDecode(jsonEncode(contents)) as Map).cast();
    }
  }

  @override
  Future<Uint8List?> loadPhoto(String id) async => photos[id];

  @override
  Future<void> savePhoto(String id, Uint8List jpeg) async {
    _save();
    photos[id] = jpeg;
    started = null;
  }

  @override
  Future<void> startPhoto(String id) async => started = id;

  @override
  Future<String?> startedPhoto() async => started;

  @override
  Future<void> cancelPhoto() async => started = null;

  @override
  Future<SavedMap?> loadMap() async =>
      mapFails ? throw Exception('broken') : map;

  @override
  Future<void> saveMap(EventMap newMap, Uint8List jpeg) async {
    _save();
    map = (map: newMap, picture: File('${newMap.name}.jpg'));
    mapFails = false;
  }

  @override
  Future<void> close() async {}

  // SpotStore has private parts that a test can't write.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A GPS that measures only what the test tells it to.
class FakeGps implements Gps {
  GpsProblem? problem;
  GpsProblem? openedSettings;
  final _fixes = StreamController<Fix>.broadcast();

  /// True while a screen is measuring.
  bool get isMeasuring => _fixes.hasListener;

  void measure(double lat, double lon, double accuracy) =>
      _fixes.add(Fix(lat: lat, lon: lon, accuracy: accuracy));

  @override
  Future<GpsProblem?> check({required bool ask}) async => problem;

  @override
  Stream<Fix> watch() => _fixes.stream;

  @override
  Future<void> openSettings(GpsProblem problem) async =>
      openedSettings = problem;
}

class FakeCamera implements Camera {
  /// What the user photographs next, or null if they go back.
  Uint8List? next;
  Uint8List? lost;

  @override
  Future<Uint8List?> takePhoto() async => next;

  @override
  Future<Uint8List?> lostPhoto() async => lost;
}

/// The smallest picture there is: one pixel.
final onePixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6'
  'kgAAAABJRU5ErkJggg==',
);

/// The example map, which is a made-up place.
final exampleMap = readMap(File('examples/phone-map.json').readAsBytesSync());
