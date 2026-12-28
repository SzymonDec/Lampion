import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'texts.dart';

/// Something is wrong with the map file. The message is written for the user.
class MapFileException implements Exception {
  const MapFileException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// What we know about the map picture: its size, and which place in the
/// terrain is where on it. The numbers come from the laptop.
class EventMap {
  const EventMap({
    required this.name,
    required this.width,
    required this.height,
    required this.metresPerPixel,
    required this.lat0,
    required this.lon0,
    required this.x,
    required this.y,
  });

  final String name;
  final int width;
  final int height;
  final double metresPerPixel;

  /// The position that [x] and [y] count from, near the middle of the map.
  final double lat0;
  final double lon0;

  /// Four numbers for each direction. [toPixel] has the formula.
  final List<double> x;
  final List<double> y;

  /// Where a position is on the picture, in pixels from the top left corner.
  ({double x, double y}) toPixel(double lat, double lon) {
    final u = lon - lon0;
    final v = lat - lat0;
    return (
      x: x[0] + x[1] * u + x[2] * v + x[3] * u * v,
      y: y[0] + y[1] * u + y[2] * v + y[3] * u * v,
    );
  }

  /// The way back: which position a pixel of the picture shows.
  ///
  /// The last part of the formula is tiny. So we guess, and use each answer
  /// to make the next one better.
  ({double lat, double lon}) toPosition(double px, double py) {
    final d = x[1] * y[2] - x[2] * y[1];
    var u = 0.0;
    var v = 0.0;
    for (var i = 0; i < 5; i++) {
      final a = px - x[0] - x[3] * u * v;
      final b = py - y[0] - y[3] * u * v;
      u = (a * y[2] - x[2] * b) / d;
      v = (x[1] * b - a * y[1]) / d;
    }
    return (lat: lat0 + v, lon: lon0 + u);
  }

  /// True if this position is on the picture.
  bool contains(double lat, double lon) {
    final p = toPixel(lat, lon);
    return p.x >= 0 && p.x <= width && p.y >= 0 && p.y <= height;
  }

  /// Everything except the picture, with the same names as in the file.
  Map<String, Object?> toJson() => {
    'lampion_map': 1,
    'name': name,
    'width': width,
    'height': height,
    'metres_per_pixel': metresPerPixel,
    'lat0': lat0,
    'lon0': lon0,
    'x': x,
    'y': y,
  };

  /// Throws a [MapFileException] if something is missing or impossible.
  factory EventMap.fromJson(Map<String, Object?> json) {
    double number(Object? value) => value is num && value.isFinite
        ? value.toDouble()
        : throw const MapFileException(Texts.mapDamaged);
    List<double> four(Object? value) => value is List && value.length == 4
        ? [for (final v in value) number(v)]
        : throw const MapFileException(Texts.mapDamaged);

    final map = EventMap(
      name: '${json['name'] ?? ''}',
      width: number(json['width']).round(),
      height: number(json['height']).round(),
      metresPerPixel: number(json['metres_per_pixel']),
      lat0: number(json['lat0']),
      lon0: number(json['lon0']),
      x: four(json['x']),
      y: four(json['y']),
    );
    if (map.width <= 0 ||
        map.height <= 0 ||
        map.metresPerPixel <= 0 ||
        map.x[1] * map.y[2] - map.x[2] * map.y[1] == 0) {
      throw const MapFileException(Texts.mapDamaged);
    }
    return map;
  }
}

/// The contents of a map file: the numbers, and the picture as a JPEG. The
/// laptop also puts the list of flags in it, as the text of spots.csv, the id of
/// the event, and which changes are [seen] in that list. Older files don't have
/// them: then the id is empty and [seen] is null. See docs/event-format.md.
typedef MapFile = ({
  EventMap map,
  Uint8List jpeg,
  Uint8List? list,
  String eventId,
  Map<String, int>? seen,
});

/// True if these bytes look like phone-map.json and not like a list. We look
/// at the contents, because a file may get another name on its way.
bool looksLikeMap(List<int> bytes) {
  for (final byte in bytes.skip(_bomLength(bytes))) {
    if (byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D) continue;
    return byte == 0x7B; // {
  }
  return false;
}

/// Some programs put three extra bytes (a BOM) at the start of a text file.
int _bomLength(List<int> b) =>
    b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF ? 3 : 0;

/// Reads phone-map.json. Throws a [MapFileException] if anything is wrong.
MapFile readMap(List<int> bytes) {
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    throw const MapFileException(Texts.mapNotComplete);
  }
  if (json is! Map<String, Object?> || !json.containsKey('lampion_map')) {
    throw const MapFileException(Texts.notALampionFile);
  }
  if (json['lampion_map'] != 1) {
    throw const MapFileException(Texts.mapTooNew);
  }
  final map = EventMap.fromJson(json);

  final Uint8List jpeg;
  try {
    jpeg = base64Decode('${json['jpeg']}');
  } on FormatException {
    throw const MapFileException(Texts.mapDamaged);
  }
  // Every JPEG starts with these two bytes.
  if (jpeg.length < 2 || jpeg[0] != 0xFF || jpeg[1] != 0xD8) {
    throw const MapFileException(Texts.mapDamaged);
  }
  final (list, id, seen) = (json['spots'], json['event'], json['seen']);
  return (
    map: map,
    jpeg: jpeg,
    // Only the names of the columns: this event has no flags yet.
    list: list is String && list.trim().contains('\n')
        ? utf8.encode(list)
        : null,
    eventId: id is String ? id : '',
    seen: seen is Map
        ? {
            for (final MapEntry(:key, :value) in seen.entries)
              if (value is int) '$key': value,
          }
        : null,
  );
}

/// [readMap], but next to the app, so that the screen doesn't freeze while
/// a large map is read.
Future<MapFile> readMapInBackground(Uint8List bytes) =>
    Isolate.run(() => readMap(bytes));

/// How far two positions are from each other, in metres, with the same answer
/// as on the laptop.
///
/// The earth is a little flat: a degree has another length to the north than
/// to the east. In Poland this is right to a millimetre for places up to 5 km
/// from each other.
double metresBetween(double lat1, double lon1, double lat2, double lon2) {
  const toRadians = pi / 180;
  const radius = 6378137.0; // of the equator, in the system that GPS uses
  const flat = 0.0066943799901413165;

  final middle = (lat1 + lat2) / 2 * toRadians;
  final w = 1 - flat * pow(sin(middle), 2);
  final east = radius / sqrt(w);
  final north = east * (1 - flat) / w;
  final dNorth = (lat2 - lat1) * toRadians * north;
  final dEast = (lon2 - lon1) * toRadians * east * cos(middle);
  return sqrt(dNorth * dNorth + dEast * dEast);
}
