import 'event_map.dart';
import 'spot.dart';

/// What a spot is on one course. A flag is a PK, a PS or a PM, or [none] as
/// long as nobody has chosen.
enum Role { start, finish, bend, pk, ps, pm, none }

/// One spot on a course. For a PS or PM, [near] is the name of its PK, in
/// capitals.
typedef CourseEntry = ({Spot spot, Role role, String near});

/// The suggested time in minutes: [basic], and [late] that comes after it.
typedef TimeLimit = ({double perKm, int basic, int late});

/// How far a PS or PM is from its PK, and how far it must be, in metres.
typedef Decoy = ({CourseEntry entry, Spot pk, double gap, double least});

/// A flag that is not on the course, but hangs close to one of its PK.
typedef NearbyFlag = ({Spot spot, Spot pk, double gap});

/// A flag that may be a decoy of [pk]. The role is [Role.none] if it hangs too
/// close for a PS and a PM.
typedef Suggestion = ({Spot spot, Role role, Spot pk, double gap});

/// KInO ZG PTTK rules from 10 January 2020: minutes per km on foot.
const _minutesPerKm = {
  'TP': (day: 27.5, night: 32.5),
  'TF': (day: 27.5, night: 32.5),
  'TD': (day: 27.5, night: 32.5),
  'TT': (day: 25.0, night: 30.0),
  'TM': (day: 25.0, night: 30.0),
  'TU': (day: 22.5, night: 27.5),
  'TJ': (day: 22.5, night: 27.5),
  'TZ': (day: 20.0, night: 25.0),
  'TS': (day: 20.0, night: 25.0),
};

/// The smallest distance of a decoy from its PK, in mm on the map.
const _leastMm = {Role.ps: 2, Role.pm: 5};

/// A flag this close to a PK may be its decoy, in mm on the map.
const _nearMm = 10;

/// One course: the spots in the order of the walk, and the decoys.
class Course {
  const Course(this.name, this.entries);

  final String name;
  final List<CourseEntry> entries;

  /// D1-TD is on stage D1. A course without a stage gives an empty text.
  String get stage => name.contains('-') ? name.split('-').first : '';

  /// The PK, in order. The first one is control number 1.
  List<Spot> get controls => [
    for (final e in entries)
      if (e.role == Role.pk) e.spot,
  ];

  /// The spots that people walk to: everything except decoys.
  List<CourseEntry> get _line => [
    for (final e in entries)
      if (!_leastMm.containsKey(e.role)) e,
  ];

  /// If this is false, the length is too short.
  bool get hasStartAndFinish =>
      _line.firstOrNull?.role == Role.start && _line.last.role == Role.finish;

  /// The length in metres, along straight lines.
  double get length {
    final line = _line;
    var metres = 0.0;
    for (var i = 1; i < line.length; i++) {
      metres += _between(line[i - 1].spot, line[i].spot);
    }
    return metres;
  }

  /// The suggested time limit, or null if the name has no category, such as
  /// TZ or E1-TZ. [climb] is in metres.
  TimeLimit? timeLimit({bool night = false, double climb = 0}) {
    final words = name.toUpperCase().split(RegExp('[^A-Z]+'));
    final minutes =
        _minutesPerKm[words.where(_minutesPerKm.containsKey).firstOrNull];
    if (minutes == null) return null;

    final perKm = night ? minutes.night : minutes.day;
    final exact = length / 1000 * perKm + controls.length + climb / 10;
    // Always up to a whole minute. But 20.0000000001 is a mistake of the
    // computer and means 20, so first leave out the last digits.
    final basic = double.parse(exact.toStringAsFixed(6)).ceil();
    return (perKm: perKm, basic: basic, late: (basic / 4).ceil());
  }

  /// Every PS and PM with its PK. It is too close if gap < least. The [scale]
  /// of the map is 10000 for 1:10000.
  List<Decoy> decoys({int scale = 10000}) => [
    for (final e in entries)
      if (_leastMm[e.role] case final mm?)
        if (_pkOf(e) case final pk?)
          (
            entry: e,
            pk: pk,
            gap: _between(e.spot, pk),
            least: mm * scale / 1000,
          ),
  ];

  /// Every PS and PM whose PK is not on this course.
  List<CourseEntry> get decoysWithoutPk => [
    for (final e in entries)
      if (_leastMm.containsKey(e.role) && _pkOf(e) == null) e,
  ];

  Spot? _pkOf(CourseEntry decoy) =>
      controls.where((pk) => pk.name.toUpperCase() == decoy.near).firstOrNull;

  /// The other flags of the event that hang up to [metres] from a PK. People
  /// may take them for a control.
  List<NearbyFlag> flagsNearPk(List<Spot> spots, {double metres = 100}) {
    final used = {for (final e in entries) e.spot.id};
    return [
      for (final spot in spots)
        if (spot.kind == Kind.flag && !used.contains(spot.id))
          for (final pk in controls)
            if (_between(spot, pk) <= metres)
              (spot: spot, pk: pk, gap: _between(spot, pk)),
    ];
  }

  /// The flags that may be decoys: each one near a PK and not on this course,
  /// with its nearest PK.
  List<Suggestion> suggestDecoys(List<Spot> spots, {int scale = 10000}) {
    final nearest = <String, NearbyFlag>{};
    for (final n in flagsNearPk(spots, metres: _nearMm * scale / 1000)) {
      final other = nearest[n.spot.id];
      if (other == null || n.gap < other.gap) nearest[n.spot.id] = n;
    }
    Role roleAt(double gap) => [Role.pm, Role.ps].firstWhere(
      (role) => gap >= _leastMm[role]! * scale / 1000,
      orElse: () => Role.none,
    );
    return [
      for (final n in nearest.values)
        (spot: n.spot, role: roleAt(n.gap), pk: n.pk, gap: n.gap),
    ];
  }
}

double _between(Spot a, Spot b) => metresBetween(a.lat, a.lon, b.lat, b.lon);
