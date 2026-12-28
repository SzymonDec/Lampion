import 'dart:convert';
import 'dart:math';

import 'spot.dart';

/// One thing that was done on this phone.
///
/// Every phone and laptop writes down its own changes and never those of the
/// others. All changes together are the event. The rules are in
/// docs/event-format.md, and the laptop's half is tools/sync.py.
typedef Change = ({
  /// 1, 2, 3 and so on, without a gap.
  int n,
  String at,

  /// Who did it. Empty until the user has typed a name.
  String by,

  /// How many changes of every laptop and phone were known here at that
  /// moment. So everybody can see if two people did different things without
  /// knowing about each other.
  Map<String, int> seen,

  /// The new values. The names of the parts are those of [partsOf].
  Map<String, Object?> set,
});

/// These columns only make sense together, so they are one part.
const placePart = '+place';
const hungPart = '+hung';

/// The name of a part, such as spot/s7c1e04b9a21/note.
String partName(String id, String part) => 'spot/$id/$part';

/// A spot in small parts. People can change different parts at the same time.
/// An empty part is left out.
Map<String, Object?> partsOf(Spot spot) => {
  'spot/${spot.id}': true,
  for (final MapEntry(:key, :value) in {
    'kind': spot.kindText,
    'name': spot.name,
    'person': spot.person,
    'note': spot.note,
    for (final MapEntry(:key, :value) in spot.extra.entries)
      if (!_notParts.contains(key)) key: value,
  }.entries)
    if (value.isNotEmpty) partName(spot.id, key): value,
  partName(spot.id, placePart): ['${spot.place.lat}', '${spot.place.lon}'],
  partName(spot.id, hungPart): [
    spot.code,
    spot.statusText,
    '${spot.hungLat ?? ''}',
    '${spot.hungLon ?? ''}',
    '${spot.accuracy ?? ''}',
    spot.hungAt,
    spot.extra['hung_by'] ?? '',
  ],
};

/// These are in the parts above already. taken_back is only for a laptop that
/// doesn't know these changes yet.
const _notParts = ['kind', 'status', 'hung_by', 'taken_back'];

/// What to write down when [before] becomes [after]. Null means: not there.
Map<String, Object?> difference(Spot? before, Spot? after) {
  if (after == null) return before == null ? {} : {'spot/${before.id}': null};
  final old = before == null ? const <String, Object?>{} : partsOf(before);
  final now = partsOf(after);
  return {
    for (final MapEntry(:key, :value) in now.entries)
      if (jsonEncode(old[key]) != jsonEncode(value)) key: value,
    for (final key in old.keys)
      if (!now.containsKey(key)) key: null,
  };
}

/// The newest value of every part that this phone changed and that a list
/// doesn't have yet. The list has the first [known] changes.
Map<String, Object?> waitingParts(List<Change> mine, int known) => {
  for (final change in mine)
    if (change.n > known) ...change.set,
};

/// True if a list with [seen] is older than one with [now]: it has nothing
/// that we don't have already.
bool isOlder(Map<String, int> seen, Map<String, int> now) =>
    seen.entries.every((e) => e.value <= (now[e.key] ?? 0)) &&
    now.entries.any((e) => e.value > (seen[e.key] ?? 0));

/// The cells for the column `changes`, one for each of [rows] rows. Every row
/// carries some of them, because Excel cuts off a very long cell.
List<String> changesInRows(List<Change> changes, int rows) => [
  for (var row = 0; row < rows; row++)
    jsonEncode([
      for (var i = row; i < changes.length; i += rows)
        {
          'n': changes[i].n,
          'at': changes[i].at,
          'by': changes[i].by,
          'seen': changes[i].seen,
          'set': changes[i].set,
        },
    ]),
];

final _random = Random.secure();

/// The name of a new log: 12 random hex characters, as on the laptop.
String newLog() =>
    List.generate(12, (_) => _random.nextInt(16).toRadixString(16)).join();
