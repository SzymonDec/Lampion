import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/list_screen.dart';
import 'package:lampion/spot.dart';
import 'package:lampion/spot_store.dart';
import 'package:material_ui/material_ui.dart';

/// Stands in for the database, which has its own tests.
class FakeStore implements SpotStore {
  List<Spot> saved = [];
  bool loadFails = false;
  bool saveFails = false;

  @override
  Future<List<Spot>> load() async =>
      loadFails ? throw Exception('broken') : saved;

  @override
  Future<void> saveNewList(List<Spot> spots) async {
    if (saveFails) throw Exception('phone is full');
    if (saved.isNotEmpty) throw const ListExistsException();
    saved = spots;
  }

  @override
  Future<void> close() async {}

  // SpotStore has private parts that a test can't write.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const savedFlag = Spot(id: 's0123456789a', name: 'S9', lat: 52.1, lon: 19.6);

/// Shows the screen. If a file is chosen, it contains [bytes].
Future<void> showScreen(
  WidgetTester tester,
  FakeStore store, [
  Uint8List? bytes,
]) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ListScreen(store: store, pickFile: () async => bytes),
    ),
  );
  await tester.pumpAndSettle();
}

/// Shows the screen and taps "Open list".
Future<void> openList(
  WidgetTester tester,
  FakeStore store,
  Uint8List? bytes,
) async {
  await showScreen(tester, store, bytes);
  await tester.tap(find.text('Open list'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('saves and shows the example list', (tester) async {
    final store = FakeStore();
    await openList(tester, store, File('examples/spots.csv').readAsBytesSync());
    expect(store.saved, hasLength(7));

    // The example has no ids, so the app says that it made them.
    expect(find.text('New ids'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text('Flags: 5'), findsOneWidget);
    for (final name in ['S1', 'S2', 'S3', 'S4', 'S5']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('top of the knoll'), findsOneWidget);
    expect(find.text('START'), findsNothing);
    expect(find.text('Open list'), findsNothing);
  });

  testWidgets('shows the person, and is quiet when ids exist', (tester) async {
    await openList(
      tester,
      FakeStore(),
      utf8.encode('id,name,lat,lon,person\ns0123456789a,S1,52.1,19.6,Kasia'),
    );
    expect(find.text('Kasia'), findsOneWidget);
    expect(find.text('New ids'), findsNothing);
  });

  testWidgets('explains a bad file and lets me try again', (tester) async {
    await openList(tester, FakeStore(), utf8.encode('name,lat,lon\nS1,x,19.6'));
    expect(find.textContaining("Line 2: lat is 'x'"), findsOneWidget);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Open list'), findsOneWidget);
  });

  testWidgets('does nothing when no file is chosen', (tester) async {
    await openList(tester, FakeStore(), null);
    expect(find.text('Open list'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('shows the saved list at the start', (tester) async {
    await showScreen(tester, FakeStore()..saved = [savedFlag]);
    expect(find.text('S9'), findsOneWidget);
    expect(find.text('Open list'), findsNothing);
  });

  testWidgets('shows no flags if they could not be saved', (tester) async {
    await openList(
      tester,
      FakeStore()..saveFails = true,
      utf8.encode('name,lat,lon\nS1,52.1,19.6'),
    );
    expect(find.textContaining('phone is full'), findsOneWidget);
    expect(find.text('S1'), findsNothing);
  });

  testWidgets('offers no new list if the old one is unreadable', (
    tester,
  ) async {
    await showScreen(tester, FakeStore()..loadFails = true);
    expect(find.textContaining('could not be read'), findsOneWidget);
    expect(find.text('Open list'), findsNothing);
  });
}
