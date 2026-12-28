import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lampion/core/course.dart';
import 'package:lampion/core/courses_csv.dart';
import 'package:lampion/core/spot.dart';
import 'package:lampion/core/spots_csv.dart';

import 'fixtures.dart';

// All places here are made up.
void main() {
  test('knows the length and time limit of the example', () {
    final spots = readSpots(File('examples/spots.csv').readAsBytesSync()).spots;
    final courses = readCourses(
      File('examples/courses.csv').readAsBytesSync(),
      spots,
    );
    expect(courses.map((c) => c.name), ['TZ', 'TU', 'TD']);

    final tz = courses.first;
    expect((tz.length / 1000).toStringAsFixed(2), '0.93');
    expect(tz.controls.map((s) => s.name), ['S1', 'S3', 'S4']);
    expect(tz.timeLimit(climb: 40), (perKm: 20.0, basic: 26, late: 7));
    expect(tz.timeLimit(night: true)?.perKm, 25);
  });

  // The answers of the Python version. See tools/make_fixtures.py.
  group('gives the same answers as the laptop:', () {
    for (final file in fixture('courses.json') as List) {
      test(file['about'], () {
        final spots = readSpots(utf8.encode(file['spots'])).spots;
        List<Course> read({required bool strict}) =>
            readCourses(utf8.encode(file['text']), spots, strict: strict);
        final refuses = throwsA(isA<SpotsFileException>());

        if (!file['finished']) {
          expect(() => read(strict: true), refuses);
        } else {
          expect(read(strict: true), hasLength(file['courses'].length));
        }
        if (file['courses'] == null) {
          expect(() => read(strict: false), refuses);
          return;
        }

        final courses = read(strict: false);
        expect(courses, hasLength(file['courses'].length));
        for (final (i, course) in courses.indexed) {
          final wanted = file['courses'][i];
          expect(
            (course.name, course.stage),
            (wanted['name'], wanted['stage']),
          );
          expect([
            for (final e in course.entries)
              [e.spot.name, _text(e.role), e.near],
          ], wanted['entries']);
          for (final answer in wanted['answers']) {
            _compare(course, spots, answer);
          }
        }
      });
    }
  });
}

/// How the laptop writes a role.
String _text(Role role) => switch (role) {
  Role.start || Role.finish || Role.bend => role.name,
  Role.pk || Role.ps || Role.pm => role.name.toUpperCase(),
  Role.none => '',
};

void _compare(Course course, List<Spot> spots, Map answer) {
  Matcher metres(num value) => closeTo(value, 0.1);

  expect(course.length, metres(answer['length']));
  expect(course.controls, hasLength(answer['pk']));

  final limit = course.timeLimit(
    night: answer['night'],
    climb: (answer['climb'] as num? ?? 0).toDouble(),
  );
  expect(limit?.perKm, answer['per_km']);
  expect(limit?.basic, answer['basic']);
  expect(limit?.late, answer['late']);

  expect([
    if (!course.hasStartAndFinish)
      'The course should begin with a start and end with a finish, '
          'or the length is too short.',
    for (final e in course.decoysWithoutPk)
      '${_text(e.role)} ${e.spot.label} needs a PK on this course.',
  ], answer['problems']);

  final decoys = course.decoys(scale: answer['scale']);
  expect(decoys, hasLength(answer['decoys'].length));
  for (final (i, d) in decoys.indexed) {
    final wanted = answer['decoys'][i];
    expect(
      [d.entry.spot.name, _text(d.entry.role), d.pk.name, d.gap < d.least],
      [wanted['spot'], wanted['role'], wanted['near'], wanted['too_close']],
    );
    expect(d.gap, metres(wanted['gap']));
    expect(d.least, wanted['least']);
  }

  final nearby = course.flagsNearPk(
    spots,
    metres: (answer['near'] as num).toDouble(),
  );
  expect(
    [
      for (final n in nearby) [n.spot.name, n.pk.name],
    ],
    [
      for (final n in answer['nearby']) [n['spot'], n['near']],
    ],
  );
  for (final (i, n) in nearby.indexed) {
    expect(n.gap, metres(answer['nearby'][i]['gap']));
  }

  expect(
    [
      for (final s in course.suggestDecoys(spots, scale: answer['scale']))
        [s.spot.name, _text(s.role), s.pk.name],
    ],
    [
      for (final s in answer['suggest']) [s['spot'], s['role'], s['near']],
    ],
  );
}
