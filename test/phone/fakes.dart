import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:lampion/phone/camera.dart';
import 'package:lampion/core/changes.dart';
import 'package:lampion/core/event_map.dart';
import 'package:lampion/phone/gps.dart';
import 'package:lampion/phone/inbox.dart';
import 'package:lampion/core/merge.dart';
import 'package:lampion/phone/safety_copy.dart';
import 'package:lampion/phone/sender.dart';
import 'package:lampion/core/spot.dart';
import 'package:lampion/phone/spot_store.dart';
import 'package:lampion/core/spots_csv.dart';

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

  /// The next change is saved, but then nothing can be read any more.
  bool breaksAfterSave = false;

  /// How many saved flags of the open event can't be read.
  int unreadable = 0;

  void _save() {
    if (saveFails) throw Exception('phone is full');
  }

  @override
  Future<List<Spot>> load() async =>
      loadFails ? throw Exception('broken') : saved;

  /// True if the next list is older than the one on the phone.
  bool isOld = false;
  String eventId = '';

  /// The log of the open event. Empty if it has none.
  String log = '';

  @override
  Future<SavedLog> loadLog(int event, String name) async =>
      (eventId: eventId, log: log, changes: const <Change>[]);

  /// The events that are not open.
  List<({List<Spot> spots, SavedMap? map})> others = [];
  String? sent;

  @override
  Future<SavedList> saveList(
    List<Spot> spots, {
    String eventId = '',
    Map<String, int>? seen,
  }) async {
    _save();
    if (isOld) return (merged: null, another: false);
    this.eventId = eventId;
    final ids = {for (final s in spots) s.id};
    final another = saved.isNotEmpty && !saved.any((s) => ids.contains(s.id));
    if (another) {
      others.add((spots: saved, map: map));
      saved = [];
      map = null;
    }
    final merged = mergeLists(saved, spots);
    saved = merged.spots;
    return (merged: merged, another: another);
  }

  @override
  Future<List<SavedEvent>> events() async => [
    if (loadFails) throw Exception('broken'),
    if (saved.isNotEmpty || map != null || unreadable > 0)
      (
        id: 0,
        eventId: eventId,
        name: map?.map.name ?? '',
        spots: saved,
        unreadable: unreadable,
        isOpen: true,
        isSent: unreadable == 0 && sent == utf8.decode(writeSpots(saved)),
      ),
    for (final (i, event) in others.indexed)
      (
        id: i + 1,
        eventId: '',
        name: event.map?.map.name ?? '',
        spots: event.spots,
        unreadable: 0,
        isOpen: false,
        isSent: true,
      ),
  ];

  @override
  Future<void> openEvent(int id) async {
    // A real database needs a moment. A second tap may come before it is done.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    _save();
    if (id == 0) return;
    final event = others.removeAt(id - 1);
    if (saved.isNotEmpty) others.add((spots: saved, map: map));
    saved = event.spots;
    map = event.map;
  }

  @override
  Future<void> newEvent() async {
    _save();
    if (saved.isNotEmpty || map != null) others.add((spots: saved, map: map));
    saved = [];
    map = null;
  }

  @override
  Future<void> deleteEvent(int id) async {
    _save();
    if (id > 0) {
      others.removeAt(id - 1);
    } else {
      saved = [];
      map = null;
    }
  }

  @override
  Future<void> markSent(Uint8List file) async {
    _save();
    sent = utf8.decode(file);
  }

  @override
  Future<Spot> update(
    String id,
    Spot Function(Spot spot) change, {
    bool removePhoto = false,
    String? removeDraft,
  }) async {
    _save();
    saved = [for (final s in saved) s.id == id ? change(s) : s];
    if (removePhoto) photos.remove(id);
    drafts.remove(removeDraft);
    if (breaksAfterSave) loadFails = true;
    return saved.firstWhere((s) => s.id == id);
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
  Future<Uint8List?> loadPhoto(String id) async =>
      loadFails ? throw Exception('broken') : photos[id];

  @override
  Future<void> savePhoto(String id, Uint8List jpeg) async {
    _save();
    photos[id] = jpeg;
    started = null;
    if (breaksAfterSave) loadFails = true;
  }

  @override
  Future<void> startPhoto(String id) async => started = id;

  @override
  Future<String?> startedPhoto() async =>
      loadFails ? throw Exception('broken') : started;

  @override
  Future<void> cancelPhoto() async => started = null;

  @override
  Future<SavedMap?> loadMap() async =>
      mapFails ? throw Exception('broken') : map;

  @override
  Future<void> saveMap(
    EventMap newMap,
    Uint8List jpeg, {
    String eventId = '',
  }) async {
    _save();
    map = (map: newMap, picture: File('${newMap.name}.jpg'));
    mapFails = false;
  }

  @override
  Future<List<File>> files() async => [File('lampion.db')];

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

class FakeInbox implements Inbox {
  Uint8List? file;
  void Function()? _onArrived;

  /// The user taps [bytes] in another app while Lampion is open.
  void arrive(List<int> bytes) {
    file = Uint8List.fromList(bytes);
    _onArrived?.call();
  }

  @override
  Future<Uint8List?> take() async {
    final taken = file;
    file = null;
    return taken;
  }

  @override
  void listen(void Function()? onArrived) => _onArrived = onArrived;
}

class FakeSender implements Sender {
  /// False if the user goes back from the share menu.
  bool finishes = true;
  final List<String> shared = [];
  final List<String> saved = [];
  Uint8List? file;

  /// Something that happens while the other app is open.
  void Function()? onSent;

  Future<bool> _send(List<String> names, String name, Uint8List bytes) async {
    if (!finishes) return false;
    names.add(name);
    file = bytes;
    onSent?.call();
    return true;
  }

  @override
  Future<bool> share(String name, Uint8List file) => _send(shared, name, file);

  @override
  Future<bool> shareFiles(List<File> files) async {
    shared.addAll(files.map((f) => f.path));
    return finishes;
  }

  @override
  Future<bool> save(String name, Uint8List file) => _send(saved, name, file);
}

/// The smallest picture there is: one pixel.
final onePixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6'
  'kgAAAABJRU5ErkJggg==',
);

/// The example map, which is a made-up place.
final exampleMap = readMap(File('examples/phone-map.json').readAsBytesSync());

/// Keeps the copies here instead of on the phone.
class FakeCopy extends SafetyCopy {
  final files = <String, String>{};

  @override
  Future<void> keep(String name, Uint8List contents) async =>
      files[name] = utf8.decode(contents);
}
