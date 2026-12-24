import 'dart:math';

/// What a spot is. Only flags are hung.
enum Kind { flag, start, finish, bend }

/// How far the work on a spot has got.
enum Status { planned, hung, collected }

/// A place in the terrain: one row of spots.csv.
class Spot {
  const Spot({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
    this.code = '',
    this.kind = Kind.flag,
    this.person = '',
    this.status = Status.planned,
    this.note = '',
    this.hungLat,
    this.hungLon,
    this.accuracy,
    this.hungAt = '',
    this.movedLat,
    this.movedLon,
    this.extra = const {},
  });

  /// Permanent and hidden. Never changes.
  final String id;

  /// A temporary label, such as S12. This is not the control number.
  final String name;

  /// The letters on the flag. Empty until the flag is hung.
  final String code;

  final Kind kind;
  final String person;
  final Status status;

  /// The planned place.
  final double lat;
  final double lon;

  final String note;

  /// What the phone measured. Null until the flag is hung.
  final double? hungLat;
  final double? hungLon;
  final double? accuracy;
  final String hungAt;

  /// Where the user put the flag on the phone's map. Null if it was not moved.
  final double? movedLat;
  final double? movedLon;

  /// Where to show the flag: the place it was moved to, or the planned place.
  ({double lat, double lon}) get place => switch ((movedLat, movedLon)) {
    (final lat?, final lon?) => (lat: lat, lon: lon),
    _ => (lat: lat, lon: lon),
  };

  /// Columns that Lampion doesn't know, kept so that nothing is lost.
  final Map<String, String> extra;

  /// This flag, now hanging. Without a [fix] it has no position yet.
  Spot hang({required String code, required DateTime at, Fix? fix}) => _with(
    code: cleanCode(code),
    status: Status.hung,
    hungAt: timeWithOffset(at),
    hungLat: fix?.lat,
    hungLon: fix?.lon,
    accuracy: fix?.accuracy,
  );

  /// The same flag with its code corrected. The time and position stay.
  Spot withCode(String code) => _with(
    code: cleanCode(code),
    status: status,
    hungAt: hungAt,
    hungLat: hungLat,
    hungLon: hungLon,
    accuracy: accuracy,
  );

  /// Uses [fix] if the flag hangs and has no position, or a less exact one.
  Spot withBetterPosition(Fix fix) {
    final old = accuracy;
    final better = hungLat == null || (old != null && fix.accuracy < old);
    if (status == Status.planned || !better) return this;
    return _with(
      code: code,
      status: status,
      hungAt: hungAt,
      hungLat: fix.lat,
      hungLon: fix.lon,
      accuracy: fix.accuracy,
    );
  }

  /// Back to planned, for when "Hung" was a mistake.
  Spot notHung() => _with(
    code: '',
    status: Status.planned,
    hungAt: '',
    hungLat: null,
    hungLon: null,
    accuracy: null,
  );

  /// A copy with new values for what happens in the forest. The id and the
  /// planned place are not in this list, so they can't change by accident.
  Spot _with({
    required String code,
    required Status status,
    required String hungAt,
    required double? hungLat,
    required double? hungLon,
    required double? accuracy,
  }) => Spot(
    id: id,
    name: name,
    lat: lat,
    lon: lon,
    code: code,
    kind: kind,
    person: person,
    status: status,
    note: note,
    hungLat: hungLat,
    hungLon: hungLon,
    accuracy: accuracy,
    hungAt: hungAt,
    movedLat: movedLat,
    movedLon: movedLon,
    extra: extra,
  );
}

/// One GPS measurement. [accuracy] is in metres, and smaller is better.
class Fix {
  const Fix({required this.lat, required this.lon, required this.accuracy});

  final double lat;
  final double lon;
  final double accuracy;
}

/// Local time and how far it is from UTC, such as 2027-01-15T07:10:05+01:00.
String timeWithOffset(DateTime at, {Duration? offset}) {
  offset ??= at.timeZoneOffset;
  String two(int n) => n.toString().padLeft(2, '0');
  final minutes = offset.inMinutes.abs();
  final sign = offset.isNegative ? '-' : '+';
  final local = at.toIso8601String().substring(0, 19); // no parts of a second
  return '$local$sign${two(minutes ~/ 60)}:${two(minutes % 60)}';
}

/// Codes are saved in capitals, so that ab and AB count as the same.
String cleanCode(String code) => code.trim().toUpperCase();

/// Another spot that already has this [code], or null.
Spot? spotWithCode(List<Spot> spots, String code, {required String exceptId}) {
  final wanted = cleanCode(code);
  for (final spot in spots) {
    if (spot.id != exceptId && cleanCode(spot.code) == wanted) return spot;
  }
  return null;
}

final _random = Random.secure();

/// A new permanent id: "s" and 11 random hex characters.
String newId() {
  final hex = List.generate(11, (_) => _random.nextInt(16).toRadixString(16));
  return 's${hex.join()}';
}
