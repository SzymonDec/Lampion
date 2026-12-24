import 'event_map.dart';
import 'spot.dart';

/// A GPS measurement worse than this, in metres, may not place the cross.
const goodForCross = 30.0;

/// A planned flag this close to the cross, in metres, may be the same flag.
const nearMetres = 25.0;

/// Where GPS wants the cross, or null if the cross must stay where it is:
/// after the user moved the map, or when GPS is bad or not on this map.
Place? gpsForCross(Fix? best, EventMap map, {required bool byHand}) {
  if (byHand || best == null || best.accuracy > goodForCross) return null;
  if (!map.contains(best.lat, best.lon)) return null;
  return (lat: best.lat, lon: best.lon);
}

/// The flags near the cross that are not hung yet, the nearest first. Three
/// are enough to choose from.
List<Spot> plannedNear(List<Spot> spots, Place cross) {
  double distance(Spot s) =>
      metresBetween(s.place.lat, s.place.lon, cross.lat, cross.lon);
  final near = [
    for (final s in spots)
      if (s.kind == Kind.flag &&
          s.status == Status.planned &&
          distance(s) <= nearMetres)
        s,
  ]..sort((a, b) => distance(a).compareTo(distance(b)));
  return near.take(3).toList();
}

/// A new flag that is not saved yet. It is kept in the database while the user
/// types, in case the app closes.
class FlagDraft {
  const FlagDraft({
    required this.code,
    required this.note,
    required this.cross,
    required this.placed,
    required this.at,
    this.fix,
  });

  final String code;
  final String note;
  final Place cross;

  /// True if GPS or the user put the cross there. False if it only stood in
  /// the middle of the map by chance.
  final bool placed;

  /// When this was typed, and what GPS measured then. The user may be
  /// somewhere else when they open Lampion again.
  final DateTime at;
  final Fix? fix;

  Map<String, Object?> toJson() => {
    'code': code,
    'note': note,
    'lat': cross.lat,
    'lon': cross.lon,
    'placed': placed,
    'at': timeWithOffset(at),
    if (fix case final fix?) 'fix': [fix.lat, fix.lon, fix.accuracy],
  };

  factory FlagDraft.fromJson(Map<String, Object?> json) => FlagDraft(
    code: json['code'] as String,
    note: json['note'] as String,
    cross: (lat: json['lat'] as double, lon: json['lon'] as double),
    placed: json['placed'] as bool,
    at: DateTime.parse(json['at'] as String).toLocal(),
    fix: switch (json['fix']) {
      [final double lat, final double lon, final double accuracy] => Fix(
        lat: lat,
        lon: lon,
        accuracy: accuracy,
      ),
      _ => null,
    },
  );
}
