import 'course.dart';
import 'spot.dart';
import 'spots_csv.dart';
import 'texts.dart';

const _flagRoles = {'PK': Role.pk, 'PS': Role.ps, 'PM': Role.pm};

/// Reads the contents of courses.csv. [spots] is the list of the same event.
///
/// Throws a [SpotsFileException] if anything is wrong. While people still plan,
/// a flag may have no role and a decoy no PK. Use [strict] when the courses
/// must be finished, for example to print them.
List<Course> readCourses(
  List<int> bytes,
  List<Spot> spots, {
  bool strict = true,
}) {
  final rows = splitRows(decodeText(bytes));
  final columns = [
    if (rows.isNotEmpty)
      for (final c in rows.first.cells) c.toLowerCase(),
  ];
  if (!['course', 'spot', 'role'].every(columns.contains)) {
    throw const SpotsFileException(Texts.notCourses);
  }

  final byName = {for (final s in spots) s.name.toUpperCase(): s};
  final courses = <String, List<CourseEntry>>{};

  for (final row in rows.skip(1)) {
    // Match each cell with the name of its column.
    final values = {
      for (final (i, cell) in row.cells.indexed)
        if (i < columns.length && columns[i].isNotEmpty) columns[i]: cell,
    };
    if (values.values.every((v) => v.isEmpty)) continue;
    String text(String column) => values[column] ?? '';
    Never fail(String problem) => throw SpotsFileException(
      Texts.mistakeInCourses('Line ${row.line}: $problem'),
    );

    final name = text('course').toUpperCase();
    if (name.isEmpty) fail(Texts.courseMissing);
    final spot = byName[text('spot').toUpperCase()];
    if (spot == null) fail(Texts.noSuchSpot(text('spot')));

    // Only a flag has a role of its own. A start is always a start.
    final role = spot.kind == Kind.flag
        ? _flagRoles[text('role').toUpperCase()] ?? Role.none
        : Role.values.byName(spot.kind.name);
    if (strict && role == Role.none) fail(Texts.needsRole(spot.name));

    final entries = courses.putIfAbsent(name, () => []);
    if (_flagRoles.containsValue(role) &&
        entries.any((e) => e.spot.id == spot.id)) {
      fail(Texts.twiceOnCourse(spot.name, name));
    }
    entries.add((spot: spot, role: role, near: text('near').toUpperCase()));
  }

  final found = [
    for (final MapEntry(:key, :value) in courses.entries) Course(key, value),
  ];
  for (final course in strict ? found : const <Course>[]) {
    if (course.decoysWithoutPk.firstOrNull case final decoy?) {
      throw SpotsFileException(
        Texts.mistakeInCourses(
          Texts.decoyNeedsPk(course.name, decoy.spot.name),
        ),
      );
    }
  }
  return found;
}
