import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/list_screen.dart';
import 'package:lampion/spot.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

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

    expect(find.text('Hung: 0 of 5'), findsOneWidget);
    for (final name in ['S1', 'S2', 'S3', 'S4', 'S5']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('top of the knoll'), findsOneWidget);
    expect(find.text('START'), findsNothing);
    expect(find.text('Open list'), findsNothing);
  });

  testWidgets('says when it made new ids', (tester) async {
    await openList(
      tester,
      FakeStore(),
      utf8.encode('name,lat,lon\nS1,52.1,19.6'),
    );
    expect(find.text('New ids'), findsOneWidget);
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
