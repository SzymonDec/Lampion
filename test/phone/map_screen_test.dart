import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/phone/buttons.dart';
import 'package:lampion/core/event_map.dart';
import 'package:lampion/phone/gps.dart';
import 'package:lampion/phone/map_screen.dart';
import 'package:lampion/phone/map_view.dart';
import 'package:lampion/core/spot.dart';
import 'package:lampion/phone/spot_store.dart';
import 'package:lampion/core/spots_csv.dart';
import 'package:lampion/core/version.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// All places here are made up.
final listFile = File('examples/spots.csv').readAsBytesSync();
final mapFile = File('examples/phone-map.json').readAsBytesSync();
final farAway = utf8.encode('id,name,lat,lon\nsfar,F1,50.1,20.6');
const savedFlag = Spot(id: 's0123456789a', name: 'S9', lat: 52.1, lon: 19.6);

void main() {
  late FakeStore store;
  late FakeGps gps;
  late List<Uint8List> files;
  late FakeSender sender;
  late FakeInbox inbox;
  late FakeCopy copy;

  setUp(() {
    store = FakeStore();
    gps = FakeGps();
    files = [];
    sender = FakeSender();
    inbox = FakeInbox();
    copy = FakeCopy();
  });

  Future<void> showScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          store: store,
          gps: gps,
          camera: FakeCamera(),
          sender: sender,
          inbox: inbox,
          safetyCopy: copy,
          pickFiles: () async => files,
          readMapFile: (bytes) async => readMap(bytes),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  /// Shows the empty app and opens [newFiles].
  Future<void> openFiles(WidgetTester tester, List<List<int>> newFiles) async {
    files = [for (final f in newFiles) Uint8List.fromList(f)];
    await showScreen(tester);
    await tap(tester, 'Load map');
  }

  /// Shows the app with the example list and map already saved.
  Future<void> showExample(WidgetTester tester) async {
    store
      ..saved = readSpots(listFile).spots
      ..map = (map: exampleMap.map, picture: File('none.jpg'));
    await showScreen(tester);
  }

  /// Opens the screen with the events, with a tap on the name at the top.
  Future<void> openEvents(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.arrow_drop_down));
    await tester.pumpAndSettle();
  }

  /// Loads [files] into the open event.
  Future<void> load(WidgetTester tester, [String button = 'Load flags']) async {
    await openEvents(tester);
    await tap(tester, button);
  }

  Finder mark(String id) =>
      find.byWidgetPredicate((w) => w is FlagMark && w.flag.id == id);
  String idOf(String name) => store.saved.firstWhere((s) => s.name == name).id;

  /// Where the middle of the circle of a flag is, in the map view.
  Offset placeOf(WidgetTester tester, String name) {
    final box = tester.getRect(mark(idOf(name)));
    return Offset(box.left + FlagMark.size / 2, box.center.dy);
  }

  Offset middle(WidgetTester tester) => tester.getCenter(find.byType(MapView));

  MePainter mePainter(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((w) => w.painter)
      .whereType<MePainter>()
      .single;

  group('opening files', () {
    /// The file for phones, with the list in it.
    List<int> forPhones(String list) => utf8.encode(
      jsonEncode({
        ...jsonDecode(utf8.decode(mapFile)) as Map<String, dynamic>,
        'spots': list,
        'event': 'jakuza',
        'seen': <String, int>{},
      }),
    );

    testWidgets('an older file changes nothing, not even the map', (
      tester,
    ) async {
      await showExample(tester);
      final before = store.map;
      store.isOld = true;
      inbox.arrive(forPhones(utf8.decode(listFile)));
      await tester.pumpAndSettle();
      expect(find.text('This file is old'), findsOneWidget);
      expect(store.map, before);
    });

    testWidgets('a kind that is unknown is kept, and I hear about it', (
      tester,
    ) async {
      final list = utf8.decode(listFile).replaceFirst('flag', 'water');
      await openFiles(tester, [forPhones(list)]);
      expect(find.text('Something is not shown'), findsOneWidget);
      expect(find.textContaining('1 place on this list is'), findsOneWidget);
      await tap(tester, 'OK');
      expect(find.text('Hung: 0 of 4'), findsOneWidget);
      expect(store.saved, hasLength(7));
    });

    testWidgets('an event without flags is opened with its map', (
      tester,
    ) async {
      await openFiles(tester, [forPhones('id,name,lat,lon\n')]);
      expect(find.byType(AlertDialog), findsNothing);
      expect(store.map, isNotNull);
    });

    testWidgets('opens the list and the map together', (tester) async {
      await openFiles(tester, [listFile, mapFile]);
      expect(store.saved, hasLength(7));
      expect(store.map, isNotNull);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Hung: 0 of 5'), findsOneWidget);
      for (final name in ['(1)', '(2)', '(3)', '(4)', '(5)']) {
        expect(find.text(name), findsOneWidget);
      }
      // Start and finish are shown, but nobody hangs them.
      expect(find.text('START'), findsOneWidget);
      expect(find.text('FINISH'), findsOneWidget);
      expect(find.text('Find me'), findsOneWidget);
    });

    testWidgets('opens one file with both, with any button', (tester) async {
      final both = jsonDecode(utf8.decode(mapFile)) as Map
        ..['spots'] = utf8.decode(listFile);
      await openFiles(tester, [utf8.encode(jsonEncode(both))]);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(FlagMark), findsNWidgets(7));
      files = [utf8.encode(jsonEncode(both))];
      await load(tester);
      expect(find.text('This is a map, not flags'), findsNothing);
      expect(find.text('Hung: 0 of 5'), findsOneWidget);
    });

    testWidgets('opens a file that started the app', (tester) async {
      inbox.file = Uint8List.fromList(listFile);
      await showScreen(tester);
      expect(find.text('Hung: 0 of 5'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('opens a file that comes while I do something else', (
      tester,
    ) async {
      await showExample(tester);
      final flag = idOf('S3');
      await tester.tap(find.text('(3)'), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'AB');
      inbox.arrive(farAway);
      await tester.pumpAndSettle();
      expect(find.text('Another event'), findsOneWidget);
      await tap(tester, 'OK');
      expect(find.text('Hung: 0 of 1'), findsOneWidget);
      expect(store.drafts[flag]?['code'], 'AB');
    });

    testWidgets('a second file waits until I answer', (tester) async {
      await showExample(tester);
      inbox.arrive(writeSpots([savedFlag], sent: {'sent_by': 'Ola'}));
      await tester.pumpAndSettle();
      inbox.arrive(farAway);
      await tester.pumpAndSettle();
      await tap(tester, 'Cancel');
      expect(find.text('Another event'), findsOneWidget);
      expect(store.saved.single.id, 'sfar');
    });

    testWidgets('opens the list first and the map later', (tester) async {
      await openFiles(tester, [listFile]);
      expect(find.text('Step 2 of 2'), findsOneWidget);
      expect(find.text('These are flags, not a map'), findsOneWidget);
      await tap(tester, 'OK');
      files = [Uint8List.fromList(mapFile)];
      await tap(tester, 'Load map');
      expect(find.byType(FlagMark), findsNWidgets(7));
    });

    testWidgets('opens the map first and the list later', (tester) async {
      await openFiles(tester, [mapFile]);
      expect(find.byType(MapView), findsOneWidget);
      expect(find.textContaining('Step 2 of 2'), findsOneWidget);
      files = [Uint8List.fromList(listFile)];
      await tap(tester, 'Load flags');
      expect(find.byType(FlagMark), findsNWidgets(7));
    });

    testWidgets('opens the good file when the other one is bad', (
      tester,
    ) async {
      await openFiles(tester, [utf8.encode('{"name": 1}'), listFile]);
      expect(find.textContaining('not a Lampion file'), findsOneWidget);
      await tap(tester, 'OK');
      expect(find.text('Hung: 0 of 5'), findsOneWidget);
    });

    testWidgets('a new map replaces the old one, the flags stay', (
      tester,
    ) async {
      await showExample(tester);
      final before = store.saved;
      files = [Uint8List.fromList(mapFile)];
      await load(tester, 'Load map');
      expect(store.map!.picture.path, 'example-map.jpg');
      expect(store.saved, same(before));
      expect(find.byType(FlagMark), findsNWidgets(7));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a map without any of the flags starts a new event, if I say so',
      (tester) async {
        await openFiles(tester, [farAway, mapFile]);
        expect(find.text('This map shows another place'), findsOneWidget);
        await tap(tester, 'Cancel');
        expect(store.map, isNull);
        await tap(tester, 'OK'); // these were flags, not a map

        files = [Uint8List.fromList(mapFile)];
        await tap(tester, 'Load map');
        await tap(tester, 'New event');
        expect(store.map?.map.name, 'example-map');
        expect(store.saved, isEmpty);
        expect(store.others.single.spots.single.id, 'sfar');
      },
    );

    testWidgets('asks about a map that was opened before the list', (
      tester,
    ) async {
      await openFiles(tester, [mapFile]);
      files = [farAway];
      await tap(tester, 'Load flags');
      expect(find.text('Is this the right map?'), findsOneWidget);
    });

    testWidgets('says when it made new ids', (tester) async {
      await openFiles(tester, [utf8.encode('name,lat,lon\nS1,52.1,19.6')]);
      await tap(tester, 'OK'); // these were flags, not a map
      expect(find.textContaining('not made by Lampion'), findsOneWidget);
    });

    testWidgets('explains a bad file and lets me try again', (tester) async {
      await openFiles(tester, [utf8.encode('name,lat,lon\nS1,x,19.6')]);
      expect(find.textContaining("Line 2: lat is 'x'"), findsOneWidget);
      await tap(tester, 'OK');
      expect(find.text('Load map'), findsOneWidget);
    });

    testWidgets('does nothing when no file is chosen', (tester) async {
      await openFiles(tester, []);
      expect(find.text('Load map'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('shows nothing that could not be saved', (tester) async {
      store.saveFails = true;
      await openFiles(tester, [listFile, mapFile]);
      for (var i = 0; i < 2; i++) {
        expect(find.textContaining('phone is full'), findsOneWidget);
        await tap(tester, 'OK');
      }
      expect(find.byType(FlagMark), findsNothing);
      expect(find.byType(MapView), findsNothing);
    });
  });

  group('events', () {
    testWidgets('another list opens another event, and I can go back', (
      tester,
    ) async {
      await showExample(tester);
      files = [farAway];
      await load(tester);
      expect(find.text('Another event'), findsOneWidget);
      await tap(tester, 'OK');
      expect(find.text('Hung: 0 of 1'), findsOneWidget);
      expect(find.byType(MapView), findsNothing);

      await openEvents(tester);
      expect(find.text('Event without a map'), findsOneWidget);
      await tap(tester, 'example-map');
      expect(find.text('Hung: 0 of 5'), findsOneWidget);
      expect(find.byType(FlagMark), findsNWidgets(7));
    });

    testWidgets('never shows the old map if the map of this event is broken', (
      tester,
    ) async {
      store.others.add((
        spots: [const Spot(id: 'sfar', name: '1', lat: 50.1, lon: 20.6)],
        map: null,
      ));
      await showExample(tester);
      expect(find.byType(MapView), findsOneWidget);
      await openEvents(tester);
      store.mapFails = true;
      await tap(tester, 'Event without a map');
      expect(find.byType(MapView), findsNothing);
    });

    testWidgets('a map of another saved event opens that event', (
      tester,
    ) async {
      store
        ..saved = readSpots(farAway).spots
        ..others.add((spots: readSpots(listFile).spots, map: null));
      await showScreen(tester);
      files = [Uint8List.fromList(mapFile)];
      await load(tester, 'Load map');
      await tap(tester, 'Open it');
      expect(find.byType(FlagMark), findsNWidgets(7));
      expect(store.others.single.map, isNull);
    });

    testWidgets('a new event is empty, and the old one can be found', (
      tester,
    ) async {
      await showExample(tester);
      await openEvents(tester);
      await tap(tester, 'Start a new event');
      expect(find.text('Step 1 of 2'), findsOneWidget);
      expect(find.textContaining('other events are safe'), findsOneWidget);
      await openEvents(tester);
      await tap(tester, 'example-map');
      expect(find.byType(FlagMark), findsNWidgets(7));
    });

    testWidgets('a map waits if its list has a problem', (tester) async {
      await showExample(tester);
      files = [Uint8List.fromList(mapFile), utf8.encode('name\nS1')];
      await load(tester);
      await tap(tester, 'OK');
      expect(find.textContaining('the list has a problem'), findsOneWidget);
      expect(store.map!.picture.path, 'none.jpg');
    });

    testWidgets('a newer list says what is new and keeps what I hung', (
      tester,
    ) async {
      await showExample(tester);
      final s1 = idOf('S1');
      await store.update(s1, (s) => s.hang(code: 'AB', at: DateTime(2027)));
      files = [
        utf8.encode(
          'id,name,lat,lon\n$s1,S1,52.1012,19.6010\nsnew,S6,52.1,19.6',
        ),
      ];
      await load(tester);
      expect(find.textContaining('New: 1.'), findsOneWidget);
      expect(find.textContaining('START, (2), (3)'), findsOneWidget);
      await tap(tester, 'OK');
      expect(find.text('Hung: 1 of 2'), findsOneWidget);
      expect(find.byType(FlagMark), findsNWidgets(2));
    });

    testWidgets('the same list again says only that it is loaded', (
      tester,
    ) async {
      await showExample(tester);
      files = [Uint8List.fromList(listFile)];
      await load(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Loaded: example-map'), findsOneWidget);
    });

    testWidgets('says when an event could not be opened or started', (
      tester,
    ) async {
      store.others.add((spots: readSpots(farAway).spots, map: null));
      await showExample(tester);
      await openEvents(tester);
      store.saveFails = true;
      for (final button in ['Event without a map', 'Start a new event']) {
        await tap(tester, button);
        expect(find.textContaining('phone is full'), findsOneWidget);
        await tap(tester, 'OK');
        expect(find.text('Your events'), findsOneWidget);
      }
      // It works again.
      store.saveFails = false;
      await tap(tester, 'Event without a map');
      expect(find.text('Hung: 0 of 1'), findsOneWidget);
    });

    testWidgets('shows the version of Lampion below the events', (
      tester,
    ) async {
      await showExample(tester);
      await openEvents(tester);
      final line = find.text('Lampion $version');
      expect(
        tester.getTopLeft(line).dy,
        greaterThan(tester.getTopLeft(find.text('example-map')).dy),
      );
    });

    testWidgets('says when the events can\'t be read', (tester) async {
      await showExample(tester);
      store.loadFails = true;
      await openEvents(tester);
      expect(find.textContaining('broken'), findsOneWidget);
    });

    testWidgets('a quick double tap opens an event only once', (tester) async {
      store.others.add((spots: readSpots(farAway).spots, map: null));
      await showExample(tester);
      await openEvents(tester);
      final row = tester.getCenter(find.text('Event without a map'));
      await tester.tapAt(row);
      await tester.tapAt(row);
      await tester.pumpAndSettle();
      expect(find.text('Hung: 0 of 1'), findsOneWidget);
    });

    testWidgets('deleting asks twice if the list was not sent', (tester) async {
      await showExample(tester);
      await openEvents(tester);
      expect(find.textContaining('Not sent yet'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tap(tester, 'Delete');
      expect(find.text('Your work is not sent!'), findsOneWidget);
      await tap(tester, 'Keep');
      expect(store.saved, hasLength(7));

      store.sent = utf8.decode(writeSpots(store.saved));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await openEvents(tester);
      expect(find.textContaining('Not sent yet'), findsNothing);
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tap(tester, 'Delete');
      expect(store.saved, isEmpty);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Step 1 of 2'), findsOneWidget);
    });
  });

  group('sending', () {
    Future<void> sendNow(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(BigButton, 'Send'));
      await tester.pumpAndSettle();
    }

    testWidgets('the app says so when everything hangs', (tester) async {
      await showExample(tester);
      expect(find.textContaining('All flags are hung'), findsNothing);
      store.saved = [
        for (final s in store.saved)
          s.kind == Kind.flag ? s.hang(code: 'AB', at: DateTime(2027)) : s,
      ];
      await openEvents(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('All flags are hung'), findsOneWidget);
      await tap(tester, 'Send');
      await tester.enterText(find.byType(TextField), 'Kuba');
      await tester.pump();
      await sendNow(tester);
      expect(find.textContaining('All flags are hung'), findsNothing);
    });

    Future<void> typeName(WidgetTester tester, String name) async {
      await tester.enterText(find.byType(TextField), name);
      await tester.pump();
    }

    testWidgets('always keeps a second copy on the phone', (tester) async {
      await showExample(tester);
      expect(copy.files.keys, ['example-map-copy-0.csv']);
      final spots = readSpots(utf8.encode(copy.files.values.single)).spots;
      expect(spots, hasLength(store.saved.length));
      expect(copy.files.values.single, isNot(contains('changes')));
    });

    testWidgets('has the log of this phone, for an event with a log', (
      tester,
    ) async {
      store
        ..eventId = 'jakuza'
        ..log = '0123456789ab';
      await showExample(tester);
      await tap(tester, 'Send');
      await typeName(tester, 'Kuba');
      await sendNow(tester);
      final rows = utf8.decode(sender.file!).split('\n');
      expect(rows[0].trim(), endsWith('sent_from,event_id,changes'));
      expect(rows[1].trim(), endsWith('0123456789ab,jakuza,[]'));
    });

    testWidgets('shares the whole list and remembers my name', (tester) async {
      await showExample(tester);
      await tap(tester, 'Send');
      await sendNow(tester);
      expect(sender.shared, isEmpty, reason: 'the name of a person is missing');

      await typeName(tester, ' Kuba N ');
      await sendNow(tester);
      expect(sender.shared, ['example-map-Kuba-N.csv']);
      final file = readSpots(sender.file!);
      expect((file.spots.length, file.sentBy), (7, 'Kuba N'));
      expect(file.spots.first.extra.keys, isNot(contains('sent_by')));
      expect(store.sent, utf8.decode(writeSpots(store.saved)));
      expect(find.textContaining('was the file really sent'), findsOneWidget);
      final phone = store.drafts[senderDraft]!['phone'];
      expect(utf8.decode(sender.file!), contains('$phone'));

      await tap(tester, 'Send');
      expect(find.text('Kuba N'), findsOneWidget);
      await tap(tester, 'Save on this phone');
      expect(sender.saved, ['example-map-Kuba-N.csv']);
      expect(utf8.decode(sender.file!), contains('$phone'));
    });

    testWidgets('a list from another phone is not loaded by accident', (
      tester,
    ) async {
      await showExample(tester);
      final before = store.saved;
      files = [
        writeSpots([savedFlag], sent: {'sent_by': 'Ola'}),
      ];
      await load(tester);
      expect(find.text("This is Ola's list"), findsOneWidget);
      await tap(tester, 'Cancel');
      expect(store.saved, same(before));
      await load(tester);
      await tap(tester, 'Load it anyway');
      expect(store.saved.single.id, savedFlag.id);
    });

    testWidgets('never says "NOT sent" about a list that was sent', (
      tester,
    ) async {
      await showExample(tester);
      await tap(tester, 'Send');
      await typeName(tester, 'Kuba');
      sender.onSent = () => store.saveFails = true;
      await sendNow(tester);
      expect(sender.shared, hasLength(1));
      expect(find.text('The list was NOT sent'), findsNothing);
      expect(find.textContaining('was the file really sent'), findsOneWidget);
    });

    testWidgets('is not sent if I go back from the share menu', (tester) async {
      sender.finishes = false;
      await showExample(tester);
      await tap(tester, 'Send');
      await typeName(tester, 'Kuba');
      await sendNow(tester);
      expect(store.sent, isNull);
      expect(find.textContaining('really sent'), findsNothing);
    });
  });

  group('what is saved', () {
    testWidgets('offers no new list if the old one is unreadable', (
      tester,
    ) async {
      store.loadFails = true;
      await showScreen(tester);
      expect(find.textContaining('could not be read'), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      await tap(tester, 'Send what is saved');
      expect(sender.shared, ['lampion.db']);
      expect(find.textContaining('was the file really sent'), findsOneWidget);
    });

    testWidgets('says once how many flags are unreadable, and shows the rest', (
      tester,
    ) async {
      store.unreadable = 2;
      await showExample(tester);
      expect(find.text("2 flags can't be shown"), findsOneWidget);
      await tap(tester, 'Send what is saved');
      expect(sender.shared, ['lampion.db']);
      expect(find.byType(FlagMark), findsNWidgets(7));

      await openEvents(tester);
      expect(find.textContaining("2 flags can't be shown"), findsOneWidget);
      await tap(tester, 'example-map');
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('keeps the flags usable if the map is unreadable', (
      tester,
    ) async {
      store
        ..saved = [savedFlag]
        ..mapFails = true;
      await showScreen(tester);
      expect(find.textContaining('Your flags are safe'), findsOneWidget);
      await tap(tester, 'List');
      await tap(tester, '(9)');
      expect(find.text('Code on the flag'), findsOneWidget);
    });
  });

  group('flags on the map', () {
    testWidgets('stand at their places on the picture', (tester) async {
      await showExample(tester);
      // At first the whole map fits on the screen, with the middle of the
      // picture in the middle.
      final view = tester.getRect(find.byType(MapView));
      final zoom = view.width / 1514;
      for (final (name, x, y) in [('S1', 837, 180), ('S3', 435, 672)]) {
        final expected = view.center + Offset(x - 757, y - 446.5) * zoom;
        expect(
          (placeOf(tester, name) - expected).distance,
          lessThan(1),
          reason: name,
        );
      }
    });

    testWidgets('move with the map but keep their size', (tester) async {
      await showExample(tester);
      final before = placeOf(tester, 'S1');
      final size = tester.getSize(mark(idOf('S1')));
      await tester.timedDragFrom(
        middle(tester) + const Offset(0, 200),
        const Offset(60, -40),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
      final moved = placeOf(tester, 'S1') - before;
      expect(moved.dx, greaterThan(30));
      expect(moved.dy, lessThan(-15));

      // Two fingers move apart: the map becomes larger.
      final gap = (placeOf(tester, 'S1') - placeOf(tester, 'S3')).distance;
      final one = await tester.startGesture(middle(tester));
      final two = await tester.startGesture(
        middle(tester) + const Offset(50, 0),
      );
      for (var i = 0; i < 10; i++) {
        await one.moveBy(const Offset(-10, 0));
        await two.moveBy(const Offset(10, 0));
        await tester.pump();
      }
      await one.up();
      await two.up();
      await tester.pumpAndSettle();
      expect(
        (placeOf(tester, 'S1') - placeOf(tester, 'S3')).distance,
        greaterThan(gap * 1.5),
      );
      expect(tester.getSize(mark(idOf('S1'))), size);
    });

    testWidgets('show where a flag was moved to', (tester) async {
      store
        ..saved = [
          const Spot(
            id: 'sa',
            name: 'A1',
            lat: 52.1012,
            lon: 19.6010,
            movedLat: 52.1003,
            movedLon: 19.6010,
          ),
          const Spot(id: 'sb', name: 'B1', lat: 52.1003, lon: 19.6010),
        ]
        ..map = (map: exampleMap.map, picture: File('none.jpg'));
      await showScreen(tester);
      expect(placeOf(tester, 'A1'), placeOf(tester, 'B1'));
    });

    testWidgets('open with a tap, and change at once when hung', (
      tester,
    ) async {
      await showExample(tester);
      await tester.tapAt(placeOf(tester, 'S3'));
      await tester.pumpAndSettle();
      expect(find.text('by the path'), findsOneWidget);
      expect(find.text('Not hung yet'), findsOneWidget);
      gps.measure(52.0995, 19.5992, 5);
      await tester.pumpAndSettle();
      expect(find.text('Not hung yet, 69 m from you'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'ab');
      await tap(tester, 'I hung it');
      await tap(tester, 'Back');
      expect(find.text('Hung: 1 of 5'), findsOneWidget);
      final s3 = mark(idOf('S3'));
      expect(
        find.descendant(of: s3, matching: find.text('AB')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: s3, matching: find.byIcon(Icons.check)),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    testWidgets('ask which one when two are close together', (tester) async {
      store
        ..saved = [
          for (final (i, lat) in [52.1000, 52.1001, 52.1015].indexed)
            Spot(id: 's$i', name: 'S$i', lat: lat, lon: 19.6, note: 'note $i'),
        ]
        ..map = (map: exampleMap.map, picture: File('none.jpg'));
      await showScreen(tester);
      await tester.tapAt(placeOf(tester, 'S1'));
      await tester.pumpAndSettle();
      expect(find.text('Which flag?'), findsOneWidget);
      expect(find.text('note 0'), findsOneWidget);
      expect(find.text('note 2'), findsNothing);
      await tester.tap(find.text('note 1'));
      await tester.pumpAndSettle();
      expect(find.text('Code on the flag'), findsOneWidget);
      expect(find.text('note 1'), findsOneWidget);
    });

    testWidgets('do nothing when I tap beside them', (tester) async {
      await showExample(tester);
      await tester.tapAt(placeOf(tester, 'S3') - const Offset(40, 0));
      await tester.pumpAndSettle();
      expect(find.byType(MapView), findsOneWidget);
    });

    testWidgets('come to the middle after a tap in the list', (tester) async {
      await showExample(tester);
      await tap(tester, 'List');
      expect(find.text('top of the knoll'), findsOneWidget);
      await tester.tap(find.text('(3)'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect((placeOf(tester, 'S3') - middle(tester)).distance, lessThan(1));
      expect(tester.widget<FlagMark>(mark(idOf('S3'))).chosen, isTrue);
    });

    for (final gap in [0, 20, 100, 200]) {
      testWidgets('do one thing after a double tap in the list, $gap ms', (
        tester,
      ) async {
        await showExample(tester);
        await tap(tester, 'List');
        final row = tester.getCenter(find.text('(3)'));
        await tester.tapAt(row);
        if (gap > 0) {
          await tester.pump();
          await tester.pump(Duration(milliseconds: gap));
        }
        await tester.tapAt(row);
        await tester.pumpAndSettle();
        expect(find.byType(MapView), findsOneWidget);
        expect(tester.widget<FlagMark>(mark(idOf('S3'))).chosen, isTrue);
      });
    }

    testWidgets('open one page after a quick double tap in the list', (
      tester,
    ) async {
      store.saved = [savedFlag];
      await showScreen(tester);
      await tap(tester, 'List');
      final row = tester.getCenter(find.text('(9)'));
      await tester.tapAt(row);
      await tester.pump();
      await tester.tapAt(row);
      await tester.pumpAndSettle();
      expect(find.text('Code on the flag'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Code on the flag'), findsNothing);
      expect(find.text('Hung: 0 of 1'), findsOneWidget);
    });

    testWidgets('start and finish can be found, but not hung', (tester) async {
      await showExample(tester);
      await tester.tapAt(placeOf(tester, 'START'));
      await tester.pumpAndSettle();
      expect(find.byType(MapView), findsOneWidget);

      await tap(tester, 'List');
      expect(find.text('Hung: 0 of 5'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('START')).dy,
        greaterThan(tester.getTopLeft(find.text('(5)')).dy),
      );
      await tap(tester, 'FINISH');
      expect(
        (placeOf(tester, 'FINISH') - middle(tester)).distance,
        lessThan(1),
      );
    });

    testWidgets('a finish outside the map has no page either', (tester) async {
      store
        ..saved = [
          savedFlag,
          const Spot(
            id: 'sfin',
            name: 'FINISH',
            kind: Kind.finish,
            lat: 52.3,
            lon: 19.6,
          ),
        ]
        ..map = (map: exampleMap.map, picture: File('none.jpg'));
      await showScreen(tester);
      await tap(tester, 'List');
      await tap(tester, 'FINISH');
      expect(find.text('FINISH is outside this map.'), findsOneWidget);
      expect(find.text('Code on the flag'), findsNothing);
    });

    testWidgets('open from the list if they are outside the map', (
      tester,
    ) async {
      store
        ..saved = [
          savedFlag,
          const Spot(id: 'sfar', name: 'FAR', lat: 52.3, lon: 19.6),
        ]
        ..map = (map: exampleMap.map, picture: File('none.jpg'));
      await showScreen(tester);
      await tap(tester, 'List');
      await tap(tester, 'FAR');
      expect(find.text('Code on the flag'), findsOneWidget);
      expect(find.text('FAR is outside this map.'), findsOneWidget);
    });
  });

  group('where I am', () {
    testWidgets('shows a dot that follows me', (tester) async {
      await showExample(tester);
      expect(find.text('Looking for your position...'), findsOneWidget);
      expect(mePainter(tester).dot, isNull);

      gps.measure(52.1012, 19.6010, 6);
      await tester.pumpAndSettle();
      expect(find.text('Your position: ±6 m'), findsOneWidget);
      // I stand at S1.
      final corner = tester.getTopLeft(find.byType(MapView));
      final s1 = placeOf(tester, 'S1') - corner;
      expect((mePainter(tester).dot! - s1).distance, lessThan(1));

      gps.measure(52.0995, 19.5982, 6);
      await tester.pumpAndSettle();
      final s3 = placeOf(tester, 'S3') - corner;
      expect((mePainter(tester).dot! - s3).distance, lessThan(1));

      // An old position must not look like a new one.
      await tester.pump(const Duration(seconds: 11));
      expect(mePainter(tester).dot, isNull);
      expect(find.text('Looking for your position...'), findsOneWidget);
    });

    testWidgets('"Find me" moves the map once and does not hold it', (
      tester,
    ) async {
      await showExample(tester);
      await tester.tap(find.text('Find me'));
      await tester.pump();
      expect(find.text('Looking for your position...'), findsNWidgets(2));

      gps.measure(52.1012, 19.6010, 6);
      await tester.pumpAndSettle();
      expect(
        (placeOf(tester, 'S1') - middle(tester)).distance,
        greaterThan(20),
      );
      await tap(tester, 'Find me');
      expect((placeOf(tester, 'S1') - middle(tester)).distance, lessThan(1));

      final before = placeOf(tester, 'S1');
      gps.measure(52.1010, 19.6015, 6);
      await tester.pumpAndSettle();
      expect(placeOf(tester, 'S1'), before);
    });

    testWidgets('says that I am outside the map', (tester) async {
      await showExample(tester);
      final before = placeOf(tester, 'S1');
      gps.measure(52.3, 19.6, 6);
      await tester.pumpAndSettle();
      expect(find.text('You are outside this map.'), findsOneWidget);
      await tap(tester, 'Find me');
      expect(placeOf(tester, 'S1'), before);
    });

    testWidgets('works without GPS, and helps to turn it on', (tester) async {
      gps.problem = GpsProblem.off;
      await showExample(tester);
      expect(find.text('GPS is off.'), findsOneWidget);
      expect(find.byType(FlagMark), findsNWidgets(7));
      await tap(tester, 'Settings');
      expect(gps.openedSettings, GpsProblem.off);

      gps.problem = null;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(gps.isMeasuring, isFalse, reason: 'saves the battery');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Looking for your position...'), findsOneWidget);
      expect(gps.isMeasuring, isTrue);
    });

    testWidgets('GPS rests while the list is open', (tester) async {
      await showExample(tester);
      expect(gps.isMeasuring, isTrue);
      await tap(tester, 'List');
      expect(gps.isMeasuring, isFalse);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(gps.isMeasuring, isTrue);
    });
  });
}
