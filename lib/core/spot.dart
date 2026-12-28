import 'dart:math';

/// What a spot is. Only flags are hung. [other] is something that only a newer
/// Lampion knows.
enum Kind { flag, start, finish, bend, other }

/// How far the work on a spot has got. [other] is again for a newer Lampion.
enum Status { planned, hung, collected, other }

/// A position on the ground.
typedef Place = ({double lat, double lon});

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

  /// A temporary label, such as 12. This is not the control number.
  final String name;

  /// The letters on the flag. Empty until the flag is hung.
  final String code;

  final Kind kind;
  final String person;
  final Status status;

  /// The planned place. For a flag added on the phone: where it was put first.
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
  Place get place => switch ((movedLat, movedLon)) {
    (final lat?, final lon?) => (lat: lat, lon: lon),
    _ => (lat: lat, lon: lon),
  };

  /// How the files say it. For [Kind.other] and [Status.other] this is the word
  /// that we don't know, so that it goes back as it came.
  String get kindText => kind == Kind.other ? extra['kind']! : kind.name;
  String get statusText =>
      status == Status.other ? extra['status']! : status.name;

  /// True if a newer Lampion is needed to show this spot.
  bool get isUnknown => kind == Kind.other || status == Status.other;

  /// True if this flag was added on a phone, and not planned on the laptop.
  bool get isNew => _newName.hasMatch(name);

  /// What the user calls this flag: the code on it, or its number until it
  /// hangs, such as (12). Older lists have S12 instead of 12.
  String get label {
    if (code.isNotEmpty) return code;
    final number = _number.firstMatch(name)?.group(1);
    return number == null ? name : '($number)';
  }

  /// Columns that Lampion doesn't know, kept so that nothing is lost.
  final Map<String, String> extra;

  /// This flag, now hanging. Without a [fix] it has no position yet.
  Spot hang({required String code, required DateTime at, Fix? fix}) => _with(
    code: cleanCode(code),
    status: Status.hung,
    hung: (at: timeWithOffset(at), fix: fix),
  );

  /// The same flag with its code corrected. The time and position stay.
  Spot withCode(String code) => _with(code: cleanCode(code));

  /// Uses [fix] if the flag hangs and has no position, or a less exact one.
  Spot withBetterPosition(Fix fix) {
    final old = accuracy;
    final better = hungLat == null || (old != null && fix.accuracy < old);
    if (status == Status.planned || !better) return this;
    return _with(hung: (at: hungAt, fix: fix));
  }

  /// Back to planned, for when "Hung" was a mistake.
  ///
  /// The laptop may have this hanging already. The time tells it which one was
  /// taken back, so it never removes a flag that someone else has hung.
  Spot notHung() => _with(
    code: '',
    status: Status.planned,
    hung: (at: '', fix: null),
    extra: hungAt.isEmpty
        ? extra
        : {
            ...extra,
            _takenBack: [...?extra[_takenBack]?.split('|'), hungAt].join('|'),
          },
  );

  /// True if [other] shows this flag hanging, but that was a mistake that was
  /// taken back here.
  bool tookBack(Spot other) =>
      extra[_takenBack]?.split('|').contains(other.hungAt) ?? false;

  /// The same flag at another place on the map. Null means the planned place.
  /// The planned place itself stays as it was.
  Spot movedTo(Place? place) => _with(moved: (place: place));

  /// The same flag with another temporary name.
  Spot renamed(String name) => _with(name: name);

  /// Adds [text] after the note that is already there.
  Spot withMoreNote(String text) {
    final more = text.trim();
    if (more.isEmpty) return this;
    return _with(note: note.isEmpty ? more : '$note; $more');
  }

  /// A copy where only the given values are new. The id and the planned place
  /// are not in this list, so they can't change by accident.
  ///
  /// [hung] and [moved] are records, because their parts may be null, and that
  /// is not the same as "leave it as it is".
  Spot _with({
    String? name,
    String? code,
    Status? status,
    String? note,
    ({String at, Fix? fix})? hung,
    ({Place? place})? moved,
    Map<String, String>? extra,
  }) => Spot(
    id: id,
    name: name ?? this.name,
    lat: lat,
    lon: lon,
    code: code ?? this.code,
    kind: kind,
    person: person,
    status: status ?? this.status,
    note: note ?? this.note,
    hungLat: hung == null ? hungLat : hung.fix?.lat,
    hungLon: hung == null ? hungLon : hung.fix?.lon,
    accuracy: hung == null ? accuracy : hung.fix?.accuracy,
    hungAt: hung == null ? hungAt : hung.at,
    movedLat: moved == null ? movedLat : moved.place?.lat,
    movedLon: moved == null ? movedLon : moved.place?.lon,
    extra: extra ?? this.extra,
  );
}

/// The column with the times of the hangings that were taken back.
const _takenBack = 'taken_back';

/// The number of a planned flag: 4, or S4 in an older list.
final _number = RegExp(r'^S?(\d+(-\d+)*)$', caseSensitive: false);

/// New-1, New-2 and so on.
final _newName = RegExp(r'^New-(\d+)$', caseSensitive: false);

/// The name for the next new flag: one more than the highest number so far.
String nextNewName(Iterable<String> names) {
  var highest = 0;
  for (final name in names) {
    final number = int.tryParse(_newName.firstMatch(name)?.group(1) ?? '');
    if (number != null) highest = max(highest, number);
  }
  return 'New-${highest + 1}';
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

/// The time on a clock, such as 07:05.
String clockTime(DateTime at) => at.toLocal().toString().substring(11, 16);

/// Codes are saved in capitals, so that ab and AB count as the same.
String cleanCode(String code) => code.trim().toUpperCase();

/// Another spot that already has this [code], or null.
Spot? spotWithCode(List<Spot> spots, String code, {String? exceptId}) {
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
