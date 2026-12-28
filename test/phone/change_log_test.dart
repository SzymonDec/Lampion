import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/core/changes.dart';
import 'package:lampion/core/spot.dart';
import 'package:lampion/phone/spot_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// What the phone writes down for the laptop. See docs/event-format.md.
void main() {
  late SpotStore store;

  setUp(() async {
    final folder = Directory.systemTemp.createTempSync('lampion');
    store = SpotStore(
      factory: databaseFactoryFfi,
      path: '${folder.path}/test.db',
    );
    addTearDown(() async {
      await store.close();
      folder.deleteSync(recursive: true);
    });
  });

  Spot flag(String id, {double lat = 52.1, String note = ''}) =>
      Spot(id: id, name: id, lat: lat, lon: 19.6, note: note);

  /// A list from the laptop that has the first [known] changes of its own log,
  /// and the first [mine] of this phone.
  Future<SavedList> load(List<Spot> plan, int known, {int mine = 0}) async =>
      store.saveList(
        plan,
        eventId: 'jakuza',
        seen: {
          'laptop': known,
          if (mine > 0) (await store.loadLog(1, '')).log: mine,
        },
      );

  Future<void> hang(String id, String code) =>
      store.update(id, (s) => s.hang(code: code, at: DateTime(2027, 1, 15, 7)));

  Future<List<Change>> changes() async =>
      (await store.loadLog(1, 'Kuba')).changes;

  Future<Spot> spot(String id) async =>
      (await store.load()).singleWhere((s) => s.id == id);

  test('every change is written down, with what was known then', () async {
    await load([flag('a'), flag('b')], 5);
    expect(await changes(), isEmpty, reason: 'the plan is not my work');
    await hang('a', 'AB');
    await store.update('b', (s) => s.movedTo((lat: 52.2, lon: 19.7)));
    final added = await store.addNewFlag((name) => flag('c').renamed(name));
    await store.hide('c');
    await store.update('a', (s) => s); // nothing

    final log = await store.loadLog(1, 'Kuba');
    expect((log.eventId, log.log.length), ('jakuza', 12));
    expect([for (final c in log.changes) c.n], [1, 2, 3, 4]);
    expect(log.changes[0].seen, {'laptop': 5});
    expect(log.changes[0].by, 'Kuba');
    expect(log.changes[0].set.keys, ['spot/a/+hung']);
    expect(log.changes[1].set, {
      'spot/b/+place': ['52.2', '19.7'],
    });
    expect(log.changes[2].set['spot/c/name'], added.name);
    expect(log.changes[3].set, {'spot/c': null});
  });

  test('a name stays when the user takes another one later', () async {
    await load([flag('a')], 1);
    await hang('a', 'AB');
    await changes();
    await store.update('a', (s) => s.withCode('CD'));
    final log = await store.loadLog(1, 'Ola');
    expect([for (final c in log.changes) c.by], ['Kuba', 'Ola']);
  });

  test('a newer list keeps only what the laptop does not have', () async {
    await load([flag('a'), flag('b')], 1);
    await hang('a', 'AB');
    await hang('b', 'CD');

    // The laptop has "a" already, and somebody has corrected its code there.
    final corrected = (await spot('a')).withCode('XY');
    await load([corrected, flag('b', note: 'wet')], 2, mine: 1);
    expect((await spot('a')).code, 'XY');
    expect(((await spot('b')).code, (await spot('b')).note), ('CD', 'wet'));
    expect((await store.events()).single.isSent, isFalse);

    // Now it has everything. "b" was deleted there.
    await load([corrected], 3, mine: 2);
    expect((await store.load()).single.id, 'a');
    expect((await store.events()).single.isSent, isTrue);
    expect(await changes(), hasLength(2), reason: 'a plan is no change');
  });

  test('an older list changes nothing', () async {
    await load([flag('a', lat: 52.2)], 3);
    final old = await load([flag('a'), flag('b')], 2);
    expect(old.merged, isNull);
    expect((await store.load()).single.lat, 52.2);
  });

  test('the log starts with what was done before the first list', () async {
    // The phone had an older version, or a list from Excel.
    await store.saveList([flag('a'), flag('b')]);
    await hang('a', 'AB');
    expect((await store.loadLog(1, 'Kuba')).log, '');
    await store.addNewFlag(
      (name) => flag('c').renamed(name).hang(code: 'CC', at: DateTime(2027)),
    );

    await load([flag('a'), flag('b')], 1);
    final first = (await changes()).single;
    expect(first.set.keys, contains('spot/a/+hung'));
    expect(first.set.keys, contains('spot/c'));
    expect(first.set.keys.where((k) => k.contains('/b')), isEmpty);
  });

  test('what another phone has hung is passed on', () async {
    await load([flag('a'), flag('b')], 1);
    final hung = flag('a').hang(code: 'AB', at: DateTime(2027));
    await store.saveList([
      hung.movedTo((lat: 52.3, lon: 19.6)),
      flag('b', lat: 52.4),
      flag('n').hang(code: 'NN', at: DateTime(2027)),
    ], eventId: 'jakuza');
    final set = (await changes()).single.set;
    expect(set.keys, contains('spot/a/+hung'));
    expect(set['spot/n'], true);
    expect(set.keys, isNot(contains('spot/b/+place')));
  });

  test('a list with only new flags is known by its event', () async {
    await load([flag('a')], 1);
    expect((await load([flag('z')], 2)).another, isFalse);
    expect(await store.events(), hasLength(1));
    final other = await store.saveList(
      [flag('q')],
      eventId: 'matnia',
      seen: {},
    );
    expect(other.another, isTrue);
  });

  test('an event that is deleted and loaded again has a new log', () async {
    await load([flag('a')], 1);
    await hang('a', 'AB');
    final before = await store.loadLog(1, '');
    await store.deleteEvent(1);
    await load([flag('a')], 1);
    final now = await store.loadLog(1, '');
    expect(now.changes, isEmpty);
    expect(now.log, isNot(before.log));
  });
}
