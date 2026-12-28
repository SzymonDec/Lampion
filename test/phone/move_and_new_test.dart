import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/core/event_map.dart';
import 'package:lampion/phone/gps.dart';
import 'package:lampion/phone/map_screen.dart';
import 'package:lampion/phone/map_view.dart';
import 'package:lampion/core/spot.dart';
import 'package:lampion/phone/spot_store.dart';
import 'package:lampion/core/spots_csv.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// All places here are made up.
void main() {
  late FakeStore store;
  late FakeGps gps;

  setUp(() {
    store = FakeStore()
      ..saved = readSpots(File('examples/spots.csv').readAsBytesSync()).spots
      ..map = (map: exampleMap.map, picture: File('none.jpg'));
    gps = FakeGps();
  });

  /// Starts the app. The second time it is like opening it again.
  Future<void> startApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          store: store,
          gps: gps,
          camera: FakeCamera(),
          inbox: FakeInbox(),
          pickFiles: () async => [File('examples/spots.csv').readAsBytesSync()],
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text), warnIfMissed: false);
    await tester.pumpAndSettle();
  }

  Future<void> measure(
    WidgetTester tester,
    double lat,
    double lon, [
    double accuracy = 5,
  ]) async {
    gps.measure(lat, lon, accuracy);
    await tester.pumpAndSettle();
  }

  /// Moves the map with one finger, slowly, so that it stops with the finger.
  Future<void> drag(WidgetTester tester, Offset by) async {
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(MapView)),
    );
    for (var i = 0; i < 20; i++) {
      await finger.moveBy(by / 20, timeStamp: Duration(milliseconds: 50 * i));
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 1));
    await finger.up(timeStamp: const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  Spot spot(String name) => store.saved.firstWhere((s) => s.name == name);

  double between(Place a, Place b) => metresBetween(a.lat, a.lon, b.lat, b.lon);

  /// What is in the middle of the map, on the screen that is on top.
  Place cross(WidgetTester tester) =>
      tester.state<MapViewState>(find.byType(MapView)).middle!.place;

  Finder field(String label) => find.widgetWithText(TextField, label);

  FilledButton button(WidgetTester tester, String text) =>
      tester.widget(find.widgetWithText(FilledButton, text));

  group('moving a flag', () {
    Future<void> openMove(WidgetTester tester, String name) async {
      await tester.tap(find.text(name), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tap(tester, 'Move');
      expect(find.text('Move $name'), findsOneWidget);
    }

    testWidgets('puts it under the cross, and undo puts it back', (
      tester,
    ) async {
      await startApp(tester);
      await openMove(tester, '(3)');
      expect(between(cross(tester), spot('S3').place), lessThan(0.1));
      expect(find.text('0 m from the plan'), findsOneWidget);

      await drag(tester, const Offset(60, -40));
      final place = cross(tester);
      final metres = between(place, spot('S3').place);
      expect(metres, greaterThan(10));
      expect(find.text('${metres.round()} m from the plan'), findsOneWidget);
      expect(spot('S3').movedLat, isNull, reason: 'nothing is saved yet');

      await tap(tester, 'Put the flag here');
      expect(between(spot('S3').place, place), lessThan(0.1));
      expect((spot('S3').lat, spot('S3').lon), (52.0995, 19.5982));
      expect(find.text('(3) moved ${metres.round()} m'), findsOneWidget);

      await tap(tester, 'Undo');
      expect((spot('S3').movedLat, spot('S3').movedLon), (null, null));
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('"Undo" goes away after 10 seconds', (tester) async {
      await startApp(tester);
      await openMove(tester, '(3)');
      await drag(tester, const Offset(60, 0));
      await tap(tester, 'Put the flag here');
      await tester.pump(const Duration(seconds: 9));
      expect(find.text('Undo'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
      expect(spot('S3').movedLat, isNotNull);
    });

    testWidgets('"Undo" goes away when I open something else', (tester) async {
      await startApp(tester);
      await openMove(tester, '(3)');
      await drag(tester, const Offset(60, 0));
      await tap(tester, 'Put the flag here');
      await tap(tester, 'List');
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('"Undo" goes away when I open a newer list', (tester) async {
      await startApp(tester);
      await openMove(tester, '(3)');
      await drag(tester, const Offset(60, 40));
      await tap(tester, 'Put the flag here');
      expect(find.text('Undo'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_drop_down));
      await tester.pumpAndSettle();
      await tap(tester, 'Load flags');
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('undoing a second move goes back to the first', (tester) async {
      const first = (lat: 52.1000, lon: 19.5990);
      store.saved = [
        for (final s in store.saved) s.name == 'S3' ? s.movedTo(first) : s,
      ];
      await startApp(tester);
      await openMove(tester, '(3)');
      await drag(tester, const Offset(60, 0));
      await tap(tester, 'Put the flag here');
      expect(spot('S3').place, isNot(first));
      await tap(tester, 'Undo');
      expect(spot('S3').place, first);
    });

    testWidgets('"Cancel" changes nothing, and so does an untouched map', (
      tester,
    ) async {
      await startApp(tester);
      await openMove(tester, '(3)');
      await drag(tester, const Offset(60, 0));
      await tap(tester, 'Cancel');
      await openMove(tester, '(3)');
      await tap(tester, 'Put the flag here');
      expect(spot('S3').movedLat, isNull);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('"Use my position" puts the cross where I am, once', (
      tester,
    ) async {
      await startApp(tester);
      await openMove(tester, '(3)');
      await tester.tap(find.text('Use my position'));
      await tester.pump();
      expect(find.text('Looking for your position...'), findsOneWidget);
      const me = (lat: 52.0997, lon: 19.5985);
      await measure(tester, me.lat, me.lon);
      expect(between(cross(tester), me), greaterThan(10));
      await tap(tester, 'Use my position');
      expect(between(cross(tester), me), lessThan(0.1));
      await measure(tester, 52.1003, 19.5985);
      expect(between(cross(tester), me), lessThan(0.1));
      await tap(tester, 'Put the flag here');
      expect(between(spot('S3').place, me), lessThan(0.1));
    });

    testWidgets('a hung flag can move, and go back to its planned place', (
      tester,
    ) async {
      store.saved = [
        for (final s in store.saved)
          s.name == 'S3'
              ? s.hang(
                  code: 'AB',
                  at: DateTime(2027),
                  fix: const Fix(lat: 52.0996, lon: 19.5983, accuracy: 4),
                )
              : s,
      ];
      await startApp(tester);
      await tap(tester, 'AB');
      expect(find.text('Back to the planned place'), findsNothing);
      await tap(tester, 'Move');
      await drag(tester, const Offset(60, 0));
      await tap(tester, 'Put the flag here');
      expect((spot('S3').code, spot('S3').hungLat), ('AB', 52.0996));

      await tap(tester, 'List');
      await tap(tester, 'AB');
      await tester.tapAt(tester.getCenter(find.byType(MapView)));
      await tester.pumpAndSettle();
      expect(find.textContaining('m from the plan'), findsOneWidget);
      await tester.ensureVisible(find.text('Back to the planned place'));
      await tap(tester, 'Back to the planned place');
      await tap(tester, 'Yes, go back');
      expect((spot('S3').movedLat, spot('S3').code), (null, 'AB'));
      expect(find.text('Back to the planned place'), findsNothing);
    });

    testWidgets('stays open and says so when it could not be saved', (
      tester,
    ) async {
      await startApp(tester);
      await openMove(tester, '(3)');
      await drag(tester, const Offset(60, 0));
      final place = cross(tester);
      store.saveFails = true;
      await tap(tester, 'Put the flag here');
      expect(find.text('NOT saved'), findsOneWidget);
      await tap(tester, 'OK');
      expect(find.text('Move (3)'), findsOneWidget);
      store.saveFails = false;
      await tap(tester, 'Put the flag here');
      expect(between(spot('S3').place, place), lessThan(0.1));
    });
  });

  group('a new flag', () {
    // Far from every planned flag of the example.
    const me = (lat: 52.1003, lon: 19.6012);

    testWidgets('is saved with only a code when GPS is good', (tester) async {
      await startApp(tester);
      await measure(tester, me.lat, me.lon);
      await tap(tester, 'New flag');
      expect(between(cross(tester), me), lessThan(0.1));
      expect(tester.testTextInput.isVisible, isTrue, reason: 'keyboard');

      await tester.enterText(field('Code'), 'x1');
      await tap(tester, 'Save');
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Saved: X1'), findsOneWidget);
      expect(find.text('Hung: 1 of 6'), findsOneWidget);

      final s = store.saved.last;
      expect((s.name, s.code, s.kind), ('New-1', 'X1', Kind.flag));
      expect(s.id, matches(RegExp(r'^s[0-9a-f]{11}$')));
      expect((s.status, s.movedLat, s.note), (Status.hung, null, ''));
      expect(between((lat: s.lat, lon: s.lon), me), lessThan(0.1));
      expect((s.hungLat, s.hungLon, s.accuracy), (me.lat, me.lon, 5));
      expect(DateTime.now().difference(DateTime.parse(s.hungAt)).inMinutes, 0);
      expect(store.drafts, isEmpty);
      // The user sees the code, never the name.
      expect(find.text('X1'), findsOneWidget);
      expect(find.text('New-1'), findsNothing);
      await tap(tester, 'List');
      expect(find.text('X1'), findsOneWidget);
      expect(find.text('New-1'), findsNothing);
    });

    testWidgets('can be undone, and its name is not used again', (
      tester,
    ) async {
      await startApp(tester);
      await measure(tester, me.lat, me.lon);
      for (final expected in ['New-1', 'New-2']) {
        await tap(tester, 'New flag');
        await tester.enterText(field('Code'), 'X1');
        await tap(tester, 'Save');
        expect(store.saved.last.name, expected);
        await tap(tester, 'Undo');
        expect(store.saved, hasLength(7));
      }
      expect(store.hidden, hasLength(2));
      expect(find.text('Hung: 0 of 5'), findsOneWidget);
    });

    testWidgets('the cross follows GPS until I move the map', (tester) async {
      await startApp(tester);
      await measure(tester, me.lat, me.lon, 20);
      await tap(tester, 'New flag');
      const better = (lat: 52.1004, lon: 19.6013);
      await measure(tester, better.lat, better.lon, 5);
      expect(between(cross(tester), better), lessThan(0.1));
      // A less exact one doesn't move it.
      await measure(tester, 52.1006, 19.6013, 12);
      expect(between(cross(tester), better), lessThan(0.1));

      await drag(tester, const Offset(50, 30));
      final byHand = cross(tester);
      expect(between(byHand, better), greaterThan(5));
      await measure(tester, me.lat, me.lon, 2);
      expect(cross(tester), byHand);
      expect(find.text('The cross stays where you put it.'), findsOneWidget);

      await tester.enterText(field('Code'), 'X1');
      await tester.enterText(field('Note (optional)'), ' ditch ');
      await tap(tester, 'Save');
      final s = store.saved.last;
      // The place is where the cross was, the measurement is from GPS.
      expect(between((lat: s.lat, lon: s.lon), byHand), lessThan(0.1));
      expect((s.hungLat, s.accuracy, s.note), (me.lat, 2, 'ditch'));
    });

    testWidgets('without GPS I must move the map first', (tester) async {
      gps.problem = GpsProblem.off;
      await startApp(tester);
      final looking = cross(tester);
      await tap(tester, 'New flag');
      expect(between(cross(tester), looking), lessThan(0.1));
      expect(
        find.text('GPS is off. Put the cross in the right place.'),
        findsOneWidget,
      );
      await tester.enterText(field('Code'), 'X1');
      expect(button(tester, 'Save').onPressed, isNull);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(store.saved, hasLength(7));

      await drag(tester, const Offset(20, 10));
      final place = cross(tester);
      await tap(tester, 'Save');
      final s = store.saved.last;
      expect(between((lat: s.lat, lon: s.lon), place), lessThan(0.1));
      expect((s.hungLat, s.hungLon, s.accuracy), (null, null, null));
    });

    testWidgets('bad GPS does not place the cross', (tester) async {
      await startApp(tester);
      final looking = cross(tester);
      await measure(tester, me.lat, me.lon, 40);
      await tap(tester, 'New flag');
      expect(between(cross(tester), looking), lessThan(0.1));
      expect(find.textContaining('GPS is not good here.'), findsOneWidget);
      expect(button(tester, 'Save').onPressed, isNull);
      // GPS becomes good.
      await measure(tester, me.lat, me.lon, 8);
      expect(between(cross(tester), me), lessThan(0.1));
      expect(button(tester, 'Save').onPressed, isNotNull);
    });

    testWidgets('the keyboard does not move the place under the cross', (
      tester,
    ) async {
      await startApp(tester);
      await measure(tester, me.lat, me.lon);
      await tap(tester, 'New flag');
      await drag(tester, const Offset(50, 30));
      final place = cross(tester);
      final height = tester.getSize(find.byType(MapView)).height;
      tester.view.viewInsets = const FakeViewPadding(bottom: 900);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(MapView)).height, lessThan(height));
      expect(between(cross(tester), place), lessThan(0.01));
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(between(cross(tester), place), lessThan(0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('takes 1 to 6 letters or digits as a code', (tester) async {
      await startApp(tester);
      await measure(tester, me.lat, me.lon);
      await tap(tester, 'New flag');
      await tap(tester, 'Save');
      expect(find.text('No code'), findsOneWidget);
      await tap(tester, 'OK');
      await tester.enterText(field('Code'), 'ż-1 ab/cdef');
      await tap(tester, 'Save');
      expect(store.saved.last.code, 'Ż1ABCD');
    });

    testWidgets('warns about a repeated code, also in small letters', (
      tester,
    ) async {
      store.saved = [
        for (final s in store.saved)
          s.name == 'S3' ? s.hang(code: 'AB', at: DateTime(2027)) : s,
      ];
      await startApp(tester);
      await measure(tester, me.lat, me.lon);
      await tap(tester, 'New flag');
      await tester.enterText(field('Code'), 'ab');
      await tap(tester, 'Save');
      expect(
        find.text('AB is already on another flag: by the path. Save anyway?'),
        findsOneWidget,
      );
      await tap(tester, 'Change it');
      expect(store.saved, hasLength(7));
      expect(find.text('ab'), findsOneWidget);
      await tap(tester, 'Save');
      await tap(tester, 'Save anyway');
      expect(store.saved.last.code, 'AB');
    });

    testWidgets('may be a planned flag, which hangs then', (tester) async {
      await startApp(tester);
      await measure(tester, 52.1012, 19.6011);
      await tap(tester, 'New flag');
      await tester.enterText(field('Code'), 'X1');
      await tester.enterText(field('Note (optional)'), 'wet');
      await tap(tester, 'Save');
      expect(find.text('Is this (1), top of the knoll?'), findsOneWidget);
      await tap(tester, 'Yes, hang (1)');

      expect(store.saved, hasLength(7), reason: 'no new row');
      final s = spot('S1');
      expect((s.code, s.status, s.hungLon), ('X1', Status.hung, 19.6011));
      expect((s.lat, s.lon, s.movedLat), (52.1012, 19.6010, null));
      expect(s.note, 'top of the knoll; wet');
      expect(store.drafts, isEmpty);

      await tap(tester, 'Undo');
      final back = spot('S1');
      expect((back.status, back.code), (Status.planned, ''));
      expect(back.note, 'top of the knoll');
    });

    testWidgets('a planned flag moves too if I put the cross by hand', (
      tester,
    ) async {
      await startApp(tester);
      await measure(tester, 52.1012, 19.6011);
      await tap(tester, 'New flag');
      await drag(tester, const Offset(8, 20));
      final place = cross(tester);
      await tester.enterText(field('Code'), 'X1');
      await tap(tester, 'Save');
      await tap(tester, 'Yes, hang (1)');
      expect(between(spot('S1').place, place), lessThan(0.1));
      expect((spot('S1').lat, spot('S1').lon), (52.1012, 19.6010));
    });

    testWidgets('"No, new flag" adds it beside the planned one', (
      tester,
    ) async {
      await startApp(tester);
      await measure(tester, 52.1012, 19.6011);
      await tap(tester, 'New flag');
      await tester.enterText(field('Code'), 'X1');
      await tap(tester, 'Save');
      await tap(tester, 'No, new flag');
      expect(store.saved, hasLength(8));
      expect(spot('S1').status, Status.planned);
    });

    testWidgets('asks one question even if there are two reasons', (
      tester,
    ) async {
      store.saved = [
        for (final s in store.saved)
          s.name == 'S3' ? s.hang(code: 'AB', at: DateTime(2027)) : s,
      ];
      await startApp(tester);
      await measure(tester, 52.1012, 19.6011);
      await tap(tester, 'New flag');
      await tester.enterText(field('Code'), 'AB');
      await tap(tester, 'Save');
      expect(
        find.text('AB is already on another flag: by the path.'),
        findsOneWidget,
      );
      expect(find.textContaining('Is this (1)'), findsOneWidget);
      await tap(tester, 'Change the code');
      expect(store.saved, hasLength(7));
      await tap(tester, 'Save');
      await tap(tester, 'No, new flag');
      expect(find.byType(AlertDialog), findsNothing);
      expect(store.saved.last.code, 'AB');
    });

    testWidgets('stays open and says so when it could not be saved', (
      tester,
    ) async {
      await startApp(tester);
      await measure(tester, me.lat, me.lon);
      await tap(tester, 'New flag');
      await tester.enterText(field('Code'), 'X1');
      store.saveFails = true;
      await tap(tester, 'Save');
      expect(find.text('NOT saved'), findsOneWidget);
      await tap(tester, 'OK');
      expect(find.text('X1'), findsOneWidget);
      store.saveFails = false;
      await tap(tester, 'Save');
      expect(store.saved.last.code, 'X1');
    });
  });

  group('text that is not saved yet', () {
    const me = (lat: 52.1003, lon: 19.6012);

    testWidgets('of a new flag is there when I open the app again', (
      tester,
    ) async {
      await startApp(tester);
      await measure(tester, me.lat, me.lon);
      await tap(tester, 'New flag');
      await drag(tester, const Offset(50, 30));
      final place = cross(tester);
      await tester.enterText(field('Code'), 'X1');
      await tester.enterText(field('Note (optional)'), 'ditch');
      await tester.pump(const Duration(seconds: 1));

      await startApp(tester);
      expect(find.text('X1'), findsOneWidget);
      expect(find.text('ditch'), findsOneWidget);
      expect(find.textContaining('Not saved yet'), findsOneWidget);
      expect(between(cross(tester), place), lessThan(0.1));

      // I walked on. The flag stays where it was, with the old measurement.
      await measure(tester, 52.0990, 19.6030, 2);
      expect(between(cross(tester), place), lessThan(0.1));
      await tap(tester, 'Save');
      final s = store.saved.last;
      expect(between((lat: s.lat, lon: s.lon), place), lessThan(0.1));
      expect(
        (s.code, s.note, s.hungLat, s.accuracy),
        ('X1', 'ditch', me.lat, 5),
      );

      await startApp(tester);
      expect(find.text('Code'), findsNothing, reason: 'the draft is finished');
    });

    testWidgets('without a place, GPS may still place it', (tester) async {
      await startApp(tester);
      await tap(tester, 'New flag');
      await tester.enterText(field('Code'), 'X1');
      await startApp(tester);
      expect(find.text('X1'), findsOneWidget);
      expect(button(tester, 'Save').onPressed, isNull);
      await measure(tester, me.lat, me.lon);
      expect(between(cross(tester), me), lessThan(0.1));
      await tap(tester, 'Save');
      expect(store.saved.last.hungLat, me.lat);
    });

    testWidgets('of a new flag goes away only when I say so', (tester) async {
      await startApp(tester);
      await measure(tester, me.lat, me.lon);
      await tap(tester, 'New flag');
      await tester.enterText(field('Code'), 'X1');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Throw this flag away?'), findsOneWidget);
      await tap(tester, 'Go on typing');
      expect(store.drafts, isNotEmpty);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, 'Throw away');
      expect(store.drafts, isEmpty);
      expect(find.text('List'), findsOneWidget);

      // Nothing typed: no question.
      await tap(tester, 'New flag');
      expect(find.text('X1'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('List'), findsOneWidget);
    });

    testWidgets('that I cleared does not come back', (tester) async {
      await startApp(tester);
      await measure(tester, me.lat, me.lon);
      await tap(tester, 'New flag');
      await tester.enterText(field('Code'), 'X1');
      expect(store.drafts, isNotEmpty);
      await tester.enterText(field('Code'), '');
      expect(store.drafts, isEmpty);
    });

    testWidgets('of a planned flag is there when I open it again', (
      tester,
    ) async {
      await startApp(tester);
      await tap(tester, '(3)');
      await tester.enterText(find.byType(TextField), 'AB');
      await startApp(tester);
      await tap(tester, '(3)');
      expect(find.text('AB'), findsOneWidget);
      expect(spot('S3').status, Status.planned);
      await tap(tester, 'I hung it');
      expect(spot('S3').code, 'AB');
      expect(store.drafts, isEmpty);
    });
  });

  testWidgets('"New flag" needs a list and a map', (tester) async {
    store.map = null;
    await startApp(tester);
    expect(find.text('New flag'), findsNothing);
    await tap(tester, 'List');
    await tap(tester, '(3)');
    expect(find.text('Move'), findsNothing);
  });

  test('the draft of a new flag has a key that is no id', () {
    expect(newFlagDraft, isNot(startsWith('s')));
  });
}
