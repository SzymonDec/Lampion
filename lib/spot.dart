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

  /// Columns that Lampion doesn't know, kept so that nothing is lost.
  final Map<String, String> extra;
}

final _random = Random.secure();

/// A new permanent id: "s" and 11 random hex characters.
String newId() {
  final hex = List.generate(11, (_) => _random.nextInt(16).toRadixString(16));
  return 's${hex.join()}';
}
