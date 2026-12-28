import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/phone/gps.dart';
import 'package:lampion/phone/map_screen.dart';
import 'package:lampion/core/spot.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

// All places here are made up.
Spot spot(int n) => Spot(id: 's$n', name: 'S$n', lat: 52.1, lon: 19.6);

void main() {
  late FakeStore store;
  late FakeGps gps;
  late FakeCamera camera;

  setUp(() {
    store = FakeStore()..saved = [spot(1), spot(2)];
    gps = FakeGps();
    camera = FakeCamera();
  });

  /// Starts the app and opens the flag called [name].
  Future<void> open(WidgetTester tester, [String name = '(1)']) async {
    tester.view.physicalSize = const Size(1080, 3600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(store: store, gps: gps, camera: camera),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
  }

  Future<void> measure(WidgetTester tester, double lat, double metres) async {
    gps.measure(lat, 19.7, metres);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> hang(WidgetTester tester, String code) async {
    await tester.enterText(find.byType(TextField), code);
    await tap(tester, 'I hung it');
  }

  testWidgets('hangs a flag with a good position', (tester) async {
    await open(tester);
    await measure(tester, 52.2, 6);
    expect(find.text('GPS: ±6 m'), findsOneWidget);
    await hang(tester, 'ab');

    final s = store.saved.first;
    expect(
      (s.code, s.status, s.hungLat, s.accuracy),
      ('AB', Status.hung, 52.2, 6),
    );
    expect(DateTime.now().difference(DateTime.parse(s.hungAt)).inMinutes, 0);
    expect(find.textContaining('Stand still'), findsNothing);

    await tap(tester, 'Back');
    expect(find.text('Hung: 1 of 2'), findsOneWidget);
    expect(find.text('AB'), findsOneWidget);
    // Positions after leaving must not change the flag.
    await measure(tester, 52.9, 1);
    expect(store.saved.first.hungLat, 52.2);
  });

  /// Is Lampion still looking for a better position?
  void expectImproving(bool yes) => expect(
    find.text('Stand still for a better position'),
    yes ? findsOneWidget : findsNothing,
  );
  const again = 'I am at the flag: measure again';

  testWidgets('saves at once without GPS, and adds the position later', (
    tester,
  ) async {
    await open(tester);
    await hang(tester, 'AB');
    expect(store.saved.first.status, Status.hung);
    expect(store.saved.first.hungLat, isNull);
    expect(find.text('No position'), findsOneWidget);
    expectImproving(true);

    await measure(tester, 52.2, 40);
    expect(store.saved.first.accuracy, 40);
    expectImproving(true);

    // A worse position changes nothing.
    await measure(tester, 52.5, 60);
    expect(store.saved.first.hungLat, 52.2);

    await measure(tester, 52.3, 8);
    expect(store.saved.first.accuracy, 8);
    expectImproving(false);

    // It is good enough now, so it doesn't change any more.
    await measure(tester, 52.4, 2);
    expect(store.saved.first.hungLat, 52.3);
  });

  testWidgets('uses the best position of the last 10 seconds', (tester) async {
    await open(tester);
    await measure(tester, 52.6, 2);
    await tester.pump(const Duration(seconds: 6));
    await measure(tester, 52.2, 5);
    await tester.pump(const Duration(seconds: 5));
    await measure(tester, 52.3, 12);
    // The first one is 11 seconds old: we may have been somewhere else.
    await hang(tester, 'AB');
    expect((store.saved.first.hungLat, store.saved.first.accuracy), (52.2, 5));
  });

  testWidgets('stops looking for a better position after 15 seconds', (
    tester,
  ) async {
    await open(tester);
    await measure(tester, 52.2, 40);
    await hang(tester, 'AB');
    await tester.pump(const Duration(seconds: 13));
    await measure(tester, 52.3, 30);
    expect(store.saved.first.hungLat, 52.3);
    await tester.pump(const Duration(seconds: 3));
    expectImproving(false);
    await measure(tester, 52.9, 3);
    expect(store.saved.first.hungLat, 52.3);
    expect(find.text(again), findsOneWidget);
  });

  testWidgets('stops looking for a better position when I tap anything', (
    tester,
  ) async {
    await open(tester);
    await measure(tester, 52.2, 40);
    await hang(tester, 'AB');
    expectImproving(true);
    await tester.tapAt(tester.getCenter(find.text('AB')));
    await tester.pumpAndSettle();
    expectImproving(false);
    await measure(tester, 52.9, 3);
    expect(store.saved.first.hungLat, 52.2);
  });

  testWidgets('measures again only when I ask', (tester) async {
    await open(tester);
    await hang(tester, 'AB');
    await tester.pump(const Duration(seconds: 16));
    await measure(tester, 52.9, 3);
    expect(store.saved.first.hungLat, isNull);
    await tester.pump(const Duration(seconds: 11));

    // The first position may take longer than 15 seconds.
    await tap(tester, again);
    await tester.pump(const Duration(seconds: 40));
    await measure(tester, 52.2, 30);
    expect(store.saved.first.hungLat, 52.2);
    await tester.pump(const Duration(seconds: 16));
    await measure(tester, 52.8, 3);
    expect(store.saved.first.hungLat, 52.2);
  });

  testWidgets('does not use a position from another place after a pause', (
    tester,
  ) async {
    await open(tester);
    await hang(tester, 'AB');
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    await measure(tester, 52.9, 3);
    expect(store.saved.first.hungLat, isNull);
  });

  testWidgets('shows the time of a flag, saved with or without offset', (
    tester,
  ) async {
    final at = DateTime(2027, 1, 10, 6, 5);
    store.saved = [
      spot(1).hang(code: 'AB', at: at),
      Spot(
        id: 's2',
        name: 'S2',
        lat: 52.1,
        lon: 19.6,
        code: 'CD',
        status: Status.hung,
        hungAt: at.toIso8601String().substring(0, 19),
      ),
    ];
    await open(tester, 'AB');
    expect(find.text('Saved, hung at 06:05'), findsOneWidget);
    await tap(tester, 'Back');
    await tap(tester, 'CD');
    expect(find.text('Saved, hung at 06:05'), findsOneWidget);
  });

  testWidgets('does not use a position that is too old', (tester) async {
    await open(tester);
    await measure(tester, 52.2, 6);
    await tester.pump(const Duration(seconds: 11));
    expect(find.text('GPS: searching...'), findsOneWidget);
    await hang(tester, 'AB');
    expect(store.saved.first.hungLat, isNull);
  });

  testWidgets('hangs a flag even when GPS is off', (tester) async {
    gps.problem = GpsProblem.off;
    await open(tester);
    expect(find.textContaining('GPS is off'), findsOneWidget);
    await hang(tester, 'AB');
    expect(store.saved.first.status, Status.hung);
    await tap(tester, 'Open settings');
    expect(gps.openedSettings, GpsProblem.off);
    await tap(tester, 'Back');
    expect(find.text('No position'), findsOneWidget);
  });

  testWidgets('warns about a repeated code, but allows it', (tester) async {
    store.saved = [
      spot(1),
      spot(2).hang(code: 'AB', at: DateTime(2027, 1, 10)),
    ];
    await open(tester);
    await hang(tester, 'ab');
    expect(find.text('AB is already on another flag.'), findsOneWidget);
    await tap(tester, 'Change it');
    expect(store.saved.first.status, Status.planned);

    await tap(tester, 'I hung it');
    await tap(tester, 'Use it anyway');
    expect(store.saved.first.code, 'AB');
  });

  testWidgets('needs a code', (tester) async {
    await open(tester);
    await hang(tester, ' ');
    expect(find.text('Type the letters on the flag.'), findsOneWidget);
    expect(store.saved.first.status, Status.planned);
  });

  testWidgets('says clearly when a flag is not saved', (tester) async {
    await open(tester);
    store.saveFails = true;
    await hang(tester, 'AB');
    expect(find.text('NOT saved'), findsOneWidget);
    await tap(tester, 'OK');
    // The code is still there, to try again.
    store.saveFails = false;
    await tap(tester, 'I hung it');
    expect(store.saved.first.code, 'AB');
  });

  testWidgets('corrects a code', (tester) async {
    await open(tester);
    await measure(tester, 52.2, 6);
    await hang(tester, 'AB');
    await tap(tester, 'Correct the code');
    await tester.enterText(find.byType(TextField), 'AC');
    await tap(tester, 'Save code');
    expect((store.saved.first.code, store.saved.first.hungLat), ('AC', 52.2));
  });

  testWidgets('takes only letters and digits as a code', (tester) async {
    await open(tester);
    await hang(tester, 'ż-1 ab/cdef');
    expect(store.saved.first.code, 'Ż1ABCD');
    await tap(tester, 'Correct the code');
    await tester.enterText(find.byType(TextField), 'a,b');
    await tap(tester, 'Save code');
    expect(store.saved.first.code, 'AB');
  });

  testWidgets('never cuts a longer code that was there before', (tester) async {
    store.saved = [spot(1).hang(code: 'ABC-DEFGH', at: DateTime(2027))];
    await open(tester, 'ABC-DEFGH');
    await tap(tester, 'Correct the code');
    // The user deletes one letter, and then types a wrong one.
    for (final text in ['ABC-DEFG', 'ABC-DEFGX']) {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
      expect(find.text('ABC-DEFG'), findsOneWidget);
    }
    await tap(tester, 'Save code');
    expect(store.saved.first.code, 'ABC-DEFG');
  });

  testWidgets('keeps a corrected code that is not saved yet', (tester) async {
    await open(tester);
    await hang(tester, 'AB');
    await tap(tester, 'Correct the code');
    await tester.enterText(find.byType(TextField), 'AC');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(store.saved.first.code, 'AB');

    await tap(tester, 'AB');
    expect(find.text('AC'), findsOneWidget);
    await tap(tester, 'Save code');
    expect(store.saved.first.code, 'AC');
    expect(store.drafts, isEmpty);
  });

  testWidgets('forgets a corrected code after "Cancel"', (tester) async {
    await open(tester);
    await hang(tester, 'AB');
    await tap(tester, 'Correct the code');
    await tester.enterText(find.byType(TextField), 'AC');
    await tap(tester, 'Cancel');
    await tap(tester, 'Back');
    await tap(tester, 'AB');
    expect(find.text('Correct the code'), findsOneWidget);
    expect(store.drafts, isEmpty);
  });

  testWidgets('does not offer the draft of another code', (tester) async {
    // This was typed before the flag was hung with "New flag".
    store
      ..saved = [spot(1).hang(code: 'AB', at: DateTime(2027))]
      ..drafts['s1'] = {'code': 'XY'};
    await open(tester, 'AB');
    expect(find.text('Correct the code'), findsOneWidget);
  });

  testWidgets('never says "NOT saved" about a flag that is saved', (
    tester,
  ) async {
    await open(tester);
    store.breaksAfterSave = true;
    await tester.enterText(find.byType(TextField), 'AB');
    await tap(tester, 'I hung it');
    expect(store.saved.first.code, 'AB');
    expect(find.text('NOT saved'), findsNothing);
    expect(find.textContaining('Saved, hung at'), findsOneWidget);
  });

  testWidgets('never says "NOT saved" about a photo that is saved', (
    tester,
  ) async {
    camera.next = onePixel;
    await open(tester);
    await hang(tester, 'AB');
    store.breaksAfterSave = true;
    await tap(tester, 'Take photo');
    expect(store.photos.keys, ['s1']);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('takes back a flag only after a question', (tester) async {
    camera.next = onePixel;
    await open(tester);
    await hang(tester, 'AB');
    await tap(tester, 'Take photo');
    expect(store.photos.keys, ['s1']);

    await tap(tester, 'Not hung');
    expect(find.textContaining('keeps them in its history'), findsOneWidget);
    await tap(tester, 'Keep');
    expect(store.saved.first.status, Status.hung);

    await tap(tester, 'Not hung');
    await tap(tester, 'Yes, not hung');
    expect(store.saved.first.status, Status.planned);
    expect(store.photos, isEmpty);
    // It can be hung again.
    await hang(tester, 'AC');
    expect(store.saved.first.code, 'AC');
  });

  testWidgets('does nothing when no photo is taken', (tester) async {
    await open(tester);
    await hang(tester, 'AB');
    await tap(tester, 'Take photo');
    expect(store.photos, isEmpty);
    expect(store.started, isNull);
  });

  testWidgets('saves a photo from before Android closed the app', (
    tester,
  ) async {
    store.started = 's2';
    camera.lost = onePixel;
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(store: store, gps: gps, camera: camera),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your photo of (2) is saved.'), findsOneWidget);
    expect(store.photos.keys, ['s2']);
  });

  testWidgets('says that this photo is saved, even if its flag is not shown', (
    tester,
  ) async {
    store.started = 'sgone';
    camera.lost = onePixel;
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(store: store, gps: gps, camera: camera),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.photos.keys, ['sgone']);
    expect(find.text('Photo saved'), findsOneWidget);
  });
}
