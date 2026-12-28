import 'dart:convert';
import 'dart:typed_data';

import 'spot.dart';
import 'texts.dart';

/// The columns Lampion knows. Any other column goes into [Spot.extra].
const spotColumns = [
  'id',
  'name',
  'code',
  'kind',
  'person',
  'status',
  'lat',
  'lon',
  'note',
  'hung_lat',
  'hung_lon',
  'accuracy',
  'hung_at',
  'moved_lat',
  'moved_lon',
];

/// Who sent a list, when, from which phone, of which event, and what was
/// changed there. Only in a list from a phone. See docs/event-format.md.
const sentColumns = [
  'sent_by',
  'sent_at',
  'sent_from',
  'event_id',
  changesColumn,
];
const changesColumn = 'changes';

/// Something is wrong with the file. The message is written for the user.
class SpotsFileException implements Exception {
  const SpotsFileException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The spots from a file, and how many of them had no id and got a new one.
/// [sentBy] and [eventId] are empty, unless a phone sent this list.
typedef SpotsFile = ({
  List<Spot> spots,
  int newIds,
  String sentBy,
  String eventId,
});

/// Reads the contents of spots.csv.
///
/// Throws a [SpotsFileException] if anything is wrong, so a list is either
/// read completely or not at all.
SpotsFile readSpots(List<int> bytes) {
  final rows = splitRows(decodeText(bytes));
  if (rows.isEmpty) throw const SpotsFileException(Texts.notALampionFile);

  final columns = [for (final c in rows.first.cells) c.toLowerCase()];
  _checkColumns(columns);

  final spots = <Spot>[];
  final names = <String>{};
  final ids = <String>{};
  var newIds = 0;
  var sentBy = '';
  var eventId = '';

  for (final row in rows.skip(1)) {
    Never fail(String problem) => throw SpotsFileException(
      Texts.mistakeInList(Texts.inLine(row.line, problem)),
    );

    // Match each cell with the name of its column.
    final values = <String, String>{};
    for (final (i, cell) in row.cells.indexed) {
      final column = i < columns.length ? columns[i] : '';
      if (column.isNotEmpty) {
        values[column] = cell;
      } else if (cell.isNotEmpty) {
        fail(Texts.columnWithoutName(cell));
      }
    }
    String text(String column) => values[column] ?? '';

    double? number(String column) {
      if (text(column).isEmpty) return null;
      final value = double.tryParse(text(column).replaceAll(',', '.'));
      if (value == null || !value.isFinite) {
        fail(Texts.notANumber(column, text(column)));
      }
      return value;
    }

    sentBy = text('sent_by');
    eventId = text('event_id');
    final name = text('name');
    if (name.isEmpty) fail(Texts.spotWithoutName);
    if (!names.add(name.toUpperCase())) fail(Texts.nameTwice(name));

    final lat = number('lat');
    final lon = number('lon');
    if (lat == null || lon == null) fail(Texts.noLatOrLon);
    if (lat <= 48.9 || lat >= 55 || lon <= 14 || lon >= 24.3) {
      fail(Texts.outsidePoland);
    }

    final movedLat = number('moved_lat');
    final movedLon = number('moved_lon');
    if ((movedLat == null) != (movedLon == null)) {
      fail(Texts.halfMoved);
    }

    // An unknown word comes from a newer Lampion. We keep it.
    final kindText = text('kind').toLowerCase();
    final kind = kindText.isEmpty
        ? Kind.flag
        : Kind.values.asNameMap()[kindText] ?? Kind.other;

    final statusText = text('status').toLowerCase();
    final status = statusText.isEmpty
        ? Status.planned
        : Status.values.asNameMap()[statusText] ?? Status.other;

    var id = text('id');
    if (id.isEmpty) {
      id = newId();
      newIds++;
    }
    if (!ids.add(id)) fail(Texts.idTwice(id));

    spots.add(
      Spot(
        id: id,
        name: name,
        code: text('code'),
        kind: kind,
        person: text('person'),
        status: status,
        lat: lat,
        lon: lon,
        note: text('note'),
        hungLat: number('hung_lat'),
        hungLon: number('hung_lon'),
        accuracy: number('accuracy'),
        hungAt: text('hung_at'),
        movedLat: movedLat,
        movedLon: movedLon,
        extra: {
          if (kind == Kind.other) 'kind': kindText,
          if (status == Status.other) 'status': statusText,
          for (final MapEntry(:key, :value) in values.entries)
            if (!spotColumns.contains(key) && !sentColumns.contains(key))
              key: value,
        },
      ),
    );
  }

  if (spots.isEmpty) {
    throw const SpotsFileException(Texts.noFlagsInFile);
  }
  return (spots: spots, newIds: newIds, sentBy: sentBy, eventId: eventId);
}

/// Writes a list that the laptop and Excel can read. Every column that came
/// with the list is in it, also those that Lampion doesn't know. [sent] has
/// the values of [sentColumns] if the list goes to the laptop, and [changes]
/// has a cell with changes for each row.
Uint8List writeSpots(
  List<Spot> spots, {
  Map<String, String> sent = const {},
  List<String>? changes,
}) {
  final columns = {
    ...spotColumns,
    for (final s in spots) ...s.extra.keys,
    ...sent.keys,
    if (changes != null) changesColumn,
  };
  final text = StringBuffer('\uFEFF')..writeln(columns.map(_cell).join(','));
  for (final (row, spot) in spots.indexed) {
    final values = {
      ...spot.extra,
      ...sent,
      changesColumn: changes?[row],
      'id': spot.id,
      'name': spot.name,
      'code': spot.code,
      'kind': spot.kindText,
      'person': spot.person,
      'status': spot.statusText,
      'lat': spot.lat,
      'lon': spot.lon,
      'note': spot.note,
      'hung_lat': spot.hungLat,
      'hung_lon': spot.hungLon,
      'accuracy': spot.accuracy,
      'hung_at': spot.hungAt,
      'moved_lat': spot.movedLat,
      'moved_lon': spot.movedLon,
    };
    text.writeln(columns.map((c) => _cell('${values[c] ?? ''}')).join(','));
  }
  return utf8.encode('$text');
}

String _cell(String value) => value.contains(RegExp('[,;"\\r\\n]'))
    ? '"${value.replaceAll('"', '""')}"'
    : value;

/// Turns bytes into text. Dart removes the BOM for us.
String decodeText(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    // For example a photo, or a list that Excel saved in another way.
    throw const SpotsFileException(Texts.notALampionFile);
  }
}

void _checkColumns(List<String> columns) {
  if (!['name', 'lat', 'lon'].every(columns.contains)) {
    throw const SpotsFileException(Texts.notALampionFile);
  }
  final seen = <String>{};
  for (final c in columns) {
    if (c.isNotEmpty && !seen.add(c)) {
      throw SpotsFileException(Texts.mistakeInList(Texts.columnTwice(c)));
    }
  }
}

/// One row, and the line of the file where it starts.
typedef CsvRow = ({int line, List<String> cells});

/// Splits CSV text into rows and cells, and leaves out empty rows.
///
/// A cell in "quotes" may contain separators and new lines. Two quotes
/// together inside it mean one real quote.
List<CsvRow> splitRows(String text) {
  text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  // Polish Excel uses semicolons. The first line shows which one we have.
  final head = text.split('\n').first;
  final separator = ';'.allMatches(head).length > ','.allMatches(head).length
      ? ';'
      : ',';

  final rows = <CsvRow>[];
  var cells = <String>[];
  var cell = StringBuffer();
  var inQuotes = false;
  var line = 1;
  var rowLine = 1;

  void endCell() {
    cells.add(cell.toString().trim());
    cell = StringBuffer();
  }

  void endRow() {
    endCell();
    if (cells.any((c) => c.isNotEmpty)) rows.add((line: rowLine, cells: cells));
    cells = [];
  }

  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (char == '\n') line++;

    if (inQuotes) {
      if (char != '"') {
        cell.write(char);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        inQuotes = false;
      }
    } else if (char == '"' && cell.isEmpty) {
      inQuotes = true;
    } else if (char == separator) {
      endCell();
    } else if (char == '\n') {
      endRow();
      rowLine = line;
    } else {
      cell.write(char);
    }
  }
  if (inQuotes) {
    throw SpotsFileException(
      Texts.mistakeInList(Texts.inLine(rowLine, Texts.quoteNotClosed)),
    );
  }
  endRow();
  return rows;
}
