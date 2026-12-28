import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/phone/sender.dart';
import 'package:lampion/core/spot.dart';
import 'package:lampion/core/spots_csv.dart';

// All places here are made up.

SpotsFile read(String text) => readSpots(utf8.encode(text));

/// Expects that reading [text] fails with a message containing [message].
void expectProblem(String text, String message) {
  expect(
    () => read(text),
    throwsA(
      isA<SpotsFileException>().having(
        (e) => e.message,
        'message',
        contains(message),
      ),
    ),
  );
}

void main() {
  test('reads the example list', () {
    final file = readSpots(File('examples/spots.csv').readAsBytesSync());

    final flags = file.spots.where((s) => s.kind == Kind.flag);
    expect(flags.map((s) => s.name), ['S1', 'S2', 'S3', 'S4', 'S5']);
    expect(flags.first.note, 'top of the knoll');
    expect(flags.first.lat, 52.1012);
    expect(flags.first.lon, 19.6010);
    expect(flags.first.status, Status.planned);
    expect(file.spots.first.kind, Kind.start);
    expect(file.spots.last.kind, Kind.finish);
  });

  test('reads every column', () {
    final spot = read(
      'id,name,code,kind,person,status,lat,lon,note,'
      'hung_lat,hung_lon,accuracy,hung_at\n'
      's0123456789a,S1,AB,flag,Kasia,hung,52.1,19.6,by the path,'
      '52.2,19.7,4.5,2027-01-10T06:30:00\n',
    ).spots.single;

    expect(spot.id, 's0123456789a');
    expect(spot.code, 'AB');
    expect(spot.person, 'Kasia');
    expect(spot.status, Status.hung);
    expect((spot.lat, spot.lon), (52.1, 19.6));
    expect((spot.hungLat, spot.hungLon), (52.2, 19.7));
    expect(spot.accuracy, 4.5);
    expect(spot.hungAt, '2027-01-10T06:30:00');
  });

  test('reads a file from Polish Excel', () {
    // A BOM, semicolons, decimal commas and Windows line ends.
    final spot = read(
      '\uFEFFname;lat;lon;note\r\nS1;52,1012;19,601;źródło, obok ścieżki\r\n',
    ).spots.single;

    expect(spot.name, 'S1');
    expect((spot.lat, spot.lon), (52.1012, 19.601));
    expect(spot.note, 'źródło, obok ścieżki');
  });

  test('reads commas, quotes and new lines inside a quoted cell', () {
    final spots = read(
      'name,lat,lon,note\n'
      'S1,52.1,19.6,"a ""big"" tree, left\nside"\n'
      'S2,52.1,19.7,ditch',
    ).spots;

    expect(spots[0].note, 'a "big" tree, left\nside');
    expect(spots[1].note, 'ditch');
  });

  test('keeps columns it does not know', () {
    final spot = read('name,lat,lon,colour\nS1,52.1,19.6,red').spots.single;
    expect(spot.extra, {'colour': 'red'});
  });

  test('reads where a flag was moved to', () {
    final spots = read(
      'name,lat,lon,moved_lat,moved_lon\n'
      'S1,52.1,19.6,52.2,19.7\nS2,52.1,19.6,,',
    ).spots;
    expect(spots[0].place, (lat: 52.2, lon: 19.7));
    expect((spots[0].lat, spots[0].lon), (52.1, 19.6));
    expect(spots[1].place, (lat: 52.1, lon: 19.6));
    expectProblem(
      'name,lat,lon,moved_lat,moved_lon\nS1,52.1,19.6,52.2,',
      'only one of moved_lat and moved_lon',
    );
  });

  test('keeps ids, and makes the missing ones', () {
    final file = read(
      'id,name,lat,lon\ns0123456789a,S1,52.1,19.6\n,S2,52.1,19.7',
    );

    expect(file.newIds, 1);
    expect(file.spots[0].id, 's0123456789a');
    expect(file.spots[1].id, matches(RegExp(r'^s[0-9a-f]{11}$')));
  });

  test('skips empty rows but still counts their lines', () {
    expect(read('name,lat,lon\n\n,,\nS1,52.1,19.6\n\n').spots, hasLength(1));
    expectProblem('name,lat,lon\n\n,,\nS1,x,19.6', "Line 4: lat is 'x'");
  });

  test('explains what is wrong with a file', () {
    expectProblem('', 'not a Lampion file');
    expectProblem('name,lat,lon\n', 'no flags');
    expectProblem('name,lat\nS1,52.1', 'not a Lampion file');
    expectProblem('name,lat,lon,lat\nS1,52.1,19.6,52.1', 'two columns');
    expectProblem('name,lat,lon\n,52.1,19.6', 'Line 2: the spot has no name');
    expectProblem('name,lat,lon\nS1,,19.6', 'lat or lon is missing');
    expectProblem('name,lat,lon\nS1,19.6,52.1', 'outside Poland');
    expectProblem('name,lat,lon\nS1,52.1,19.6,oops', 'has no name');
    expectProblem('name,lat,lon\n"S1,52.1,19.6', 'never closed');
    expectProblem(
      'name,lat,lon\nS1,52.1,19.6\ns1,52.1,19.7',
      'Line 3: the name s1 is used twice',
    );
    expectProblem(
      'id,name,lat,lon\ns1a,S1,52.1,19.6\ns1a,S2,52.1,19.7',
      'Line 3: the id s1a is used twice',
    );
  });

  test('explains a file that is not UTF-8', () {
    // 0xB3 is the letter ł in the old Windows encoding.
    expect(() => readSpots([0xB3]), throwsA(isA<SpotsFileException>()));
  });

  test('writes a list that can be read again, with every column', () {
    const spot = Spot(
      id: 's1',
      name: 'S1',
      code: 'AB',
      person: 'Kasia',
      status: Status.hung,
      lat: 52.1012,
      lon: 19.6,
      note: 'źródło; "duże",\ndrzewo',
      hungLat: 52.2,
      hungLon: 19.7,
      accuracy: 4.5,
      hungAt: '2027-01-10T06:30:00+01:00',
      movedLat: 52.3,
      movedLon: 19.8,
      extra: {'hung_by': '', 'colour': 'red'},
    );
    const start = Spot(
      id: 's2',
      name: 'START',
      kind: Kind.start,
      lat: 52,
      lon: 19.5,
    );
    final file = writeSpots([spot, start]);
    expect(file.take(3), [0xEF, 0xBB, 0xBF], reason: 'for Excel');
    expect(
      utf8.decode(file).split('\n').first,
      '${spotColumns.join(',')},hung_by,colour',
    );
    final [first, second] = readSpots(file).spots;
    expect((first.note, first.movedLat), (spot.note, 52.3));
    expect((first.accuracy, first.hungAt), (4.5, spot.hungAt));
    expect(first.extra, spot.extra);
    expect((second.kind, second.hungLat), (Kind.start, null));
    // What is read is written in the same way.
    expect(writeSpots([first]), writeSpots([spot]));
  });

  test('cleans the name of a file and finds the person in it', () {
    expect(cleanFileName(' jakuza: E1/kuba.CSV '), 'jakuza-E1-kuba');
  });

  test('keeps what only a newer Lampion knows', () {
    final spots = read(
      'name,lat,lon,kind,status\n'
      '1,52.1,19.6,water,\n2,52.1,19.6,flag,checked\n3,52.1,19.6,flag,hung\n',
    ).spots;
    expect([for (final s in spots) s.isUnknown], [true, true, false]);
    final again = readSpots(writeSpots(spots)).spots;
    expect(
      [for (final s in again) (s.kindText, s.statusText)],
      [('water', 'planned'), ('flag', 'checked'), ('flag', 'hung')],
    );
  });

  test('says exactly what is wrong in the list', () {
    const start = 'id,name,lat,lon,kind,status,moved_lat,moved_lon,\n';
    for (final (file, problem) in [
      (
        '${start}a,1,52.1,19.6,,,,,x',
        "Line 2: 'x' is in a column that has no name.",
      ),
      ('${start}a,1,b,19.6', "Line 2: lat is 'b', which is not a number."),
      ('${start}a,,52.1,19.6', 'Line 2: the spot has no name.'),
      (
        '${start}a,1,52.1,19.6\nb,1,52.1,19.6',
        'Line 3: the name 1 is used twice.',
      ),
      ('${start}a,1,52.1', 'Line 2: lat or lon is missing.'),
      (
        '${start}a,1,19.6,52.1',
        'Line 2: this position is outside Poland. Are lat and lon swapped?',
      ),
      (
        '${start}a,1,52.1,19.6,,,52.1',
        'Line 2: only one of moved_lat and moved_lon is filled in.',
      ),
      (
        '${start}a,1,52.1,19.6\na,2,52.1,19.6',
        'Line 3: the id a is used twice.',
      ),
      ('name,lat,lon,lat', 'There are two columns called lat.'),
      ('name,lat,lon\n"1,52.1,19.6', 'Line 2: a quote (") is never closed.'),
    ]) {
      expect(
        () => readSpots(utf8.encode(file)),
        throwsA(
          isA<SpotsFileException>().having(
            (e) => e.message.split('\n').last,
            'message',
            problem,
          ),
        ),
      );
    }
  });
}
