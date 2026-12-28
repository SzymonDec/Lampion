import 'changes.dart';
import 'event_map.dart';
import 'spot.dart';

/// What a newer list of the same event changes on this phone.
typedef Merged = ({
  /// Every spot of the event as it must be now.
  List<Spot> spots,

  /// How many spots the plan has that this phone didn't know.
  int added,

  /// Not in the plan any more, and never hung.
  List<Spot> removed,

  /// Moved on this phone, and moved to another place in the plan too. The
  /// phone's place stays, but the user must know about it.
  List<Spot> movedByBoth,
});

/// Puts a newer [plan] together with [mine], the spots on this phone.
///
/// The plan decides what is planned. The phone decides what it has hung, and
/// where it moved a flag.
///
/// [waiting] has every part that was changed here and that the plan doesn't
/// have yet, see [waitingParts]. An older file doesn't tell us. Then it is
/// null, and we compare the two lists and guess.
Merged mergeLists(
  List<Spot> mine,
  List<Spot> plan, {
  Map<String, Object?>? waiting,
}) {
  final byId = {for (final spot in mine) spot.id: spot};
  final merged = <Spot>[];
  final movedByBoth = <Spot>[];
  var added = 0;
  for (final planned in plan) {
    final old = byId.remove(planned.id);
    // Added here, sent, and then removed here.
    final key = 'spot/${planned.id}';
    if (waiting != null && waiting.containsKey(key) && waiting[key] == null) {
      continue;
    }
    if (old == null) added++;
    final spot = old == null ? planned : _merge(old, planned, waiting);
    merged.add(spot);
    if (old?.movedLat != null &&
        spot.movedLat != null &&
        !_samePlace((lat: old!.lat, lon: old.lon), planned)) {
      movedByBoth.add(spot);
    }
  }

  // What is left is only on this phone.
  final removed = <Spot>[];
  final names = [for (final spot in merged) spot.name];
  for (final spot in byId.values) {
    final keep =
        spot.status != Status.planned &&
        (waiting == null || _isWaiting(waiting, spot, hungPart));
    if (!keep) {
      removed.add(spot);
    } else {
      merged.add(spot.renamed(_freeName(spot, names)));
      names.add(merged.last.name);
    }
  }
  return (
    spots: merged,
    added: added,
    removed: removed,
    movedByBoth: movedByBoth,
  );
}

bool _isWaiting(Map<String, Object?> waiting, Spot spot, String part) =>
    waiting.containsKey(partName(spot.id, part));

Spot _merge(Spot mine, Spot plan, Map<String, Object?>? waiting) {
  final hungByMe = waiting == null
      // An older list may still show a hanging that was taken back here.
      ? mine.status != Status.planned || mine.tookBack(plan)
      : _isWaiting(waiting, mine, hungPart);
  final hung = hungByMe ? mine : plan;
  final movedByMe = waiting == null
      ? mine.movedLat != null
      : _isWaiting(waiting, mine, placePart);
  final moved = !movedByMe
      ? plan
      : plan.movedTo(_samePlace(mine.place, plan) ? null : mine.place);
  final note = waiting != null
      ? (_isWaiting(waiting, mine, 'note') ? mine.note : plan.note)
      // I may have added something to the note when I hung the flag.
      : (plan.note.contains(hung.note) ? plan.note : hung.note);
  return Spot(
    id: mine.id,
    name: plan.name,
    kind: plan.kind,
    person: plan.person,
    lat: plan.lat,
    lon: plan.lon,
    note: note,
    code: hung.code,
    status: hung.status,
    hungLat: hung.hungLat,
    hungLon: hung.hungLon,
    accuracy: hung.accuracy,
    hungAt: hung.hungAt,
    movedLat: moved.movedLat,
    movedLon: moved.movedLon,
    extra: {
      ...mine.extra,
      ...plan.extra,
      // Who hung it belongs to the code and the time.
      if (hungByMe) 'hung_by': mine.extra['hung_by'] ?? '',
    },
  );
}

/// The laptop counts less than half a metre as the same place too.
bool _samePlace(Place place, Spot plan) =>
    metresBetween(place.lat, place.lon, plan.lat, plan.lon) < 0.5;

/// Every name may be in the list only once, or the laptop can't read it.
String _freeName(Spot spot, List<String> taken) {
  final used = {for (final name in taken) name.toUpperCase()};
  if (!used.contains(spot.name.toUpperCase())) return spot.name;
  if (spot.isNew) return nextNewName(taken);
  var n = 2;
  while (used.contains('${spot.name}-$n'.toUpperCase())) {
    n++;
  }
  return '${spot.name}-$n';
}
