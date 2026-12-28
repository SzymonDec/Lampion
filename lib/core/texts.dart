import 'spot.dart';

/// The texts that the user sees, in one place, so that the app can be
/// translated later.
abstract final class Texts {
  // Opening files
  static const loadMap = 'Load map';
  static const loadFlags = 'Load flags';
  static const step1 = 'Step 1 of 2';
  static const loadMapFirst =
      'Did you get a file in WhatsApp or Messenger? Tap it there and choose '
      'Lampion.\n\nOr tap "$loadMap" below and choose the file.';
  static const othersAreSafe =
      'Your other events are safe. To see them, tap the name at the top.';
  static const step2 = 'Step 2 of 2';
  static const noMapYet = 'There is no map yet.';
  static const loadMapNow =
      '✔ The flags are loaded.\n\nNow tap "$loadMap" and choose the map.';
  static const loadFlagsNow =
      '✔ The map is loaded.\nStep 2 of 2: tap "$loadFlags" below.';
  static const allHung = 'All flags are hung. Now tap "$share" at the top.';
  static String loaded(String event) => 'Loaded: $event';
  static const notAMap = 'These are flags, not a map';
  static const notAMapText =
      'That is all right: the flags are loaded. The map did not change.';
  static const notFlags = 'This is a map, not flags';
  static const notFlagsText =
      'That is all right: the map is loaded. The flags did not change.';
  static const opening = 'Opening...';
  static const fileProblem = 'This file can\'t be used';
  static const notSaved = 'The file was NOT loaded';
  static const olderList = 'This file is old';
  static const olderListText =
      'The phone has a newer list already. Nothing was changed.';
  static const newerNeeded = 'Something is not shown';
  static String newerNeededText(int count) =>
      '${count == 1 ? '1 place on this list is' : '$count places on this list are'} '
      'of a kind that this Lampion does not know. Nothing is lost, but you '
      "can't see it here. You need a newer Lampion.";
  static const notALampionFile =
      'This is not a Lampion file. Ask for it again.';
  static const noFlagsInFile = 'There are no flags in this file.';
  static String mistakeInList(String mistake) =>
      'The list has a mistake. Show this to the person who sent it:\n\n$mistake';
  static String inLine(int line, String mistake) => 'Line $line: $mistake';
  static String columnWithoutName(String cell) =>
      "'$cell' is in a column that has no name.";
  static String notANumber(String column, String cell) =>
      "$column is '$cell', which is not a number.";
  static const spotWithoutName = 'the spot has no name.';
  static String nameTwice(String name) => 'the name $name is used twice.';
  static String idTwice(String id) => 'the id $id is used twice.';
  static const noLatOrLon = 'lat or lon is missing.';
  static const outsidePoland =
      'this position is outside Poland. Are lat and lon swapped?';
  static const halfMoved = 'only one of moved_lat and moved_lon is filled in.';
  static String columnTwice(String column) =>
      'There are two columns called $column.';
  static const quoteNotClosed = 'a quote (") is never closed.';
  static String tryAgain(Object error) =>
      'Try again. If it happens again, restart the phone. If that does not '
      'help, show this to the organiser:\n\n$error';
  static const twoEvents =
      'This list has flags from two events. Nothing was changed.';
  static const otherEvent = 'Another event';
  static const otherEventText =
      'This list belongs to another event, so that event is open now. The one '
      'before it is still on the phone: tap the name at the top to see it.';
  static const updated = 'The list is updated';
  static String updatedText(
    int added,
    List<Spot> removed,
    List<Spot> movedByBoth,
  ) => [
    'New: $added. Everything you hung is still here.',
    if (removed.isNotEmpty) 'Not in the plan any more: ${_names(removed)}.',
    if (movedByBoth.isNotEmpty)
      'You moved ${_names(movedByBoth)}, but the plan has a new place too. '
          'Your place is kept. To use the plan, open the flag and tap '
          '"$backToPlan".',
  ].join('\n\n');
  static String _names(List<Spot> spots) =>
      spots.map((s) => s.label).join(', ');
  static const newIds = 'You can use this list, but...';
  static const newIdsText =
      'It was not made by Lampion on the laptop. If several people hang flags, '
      'their lists can\'t be put together later. Ask for a file from Lampion.';
  static const wrongMap = 'Is this the right map?';
  static const wrongMapText =
      'None of your flags are on it. Ask for the map and the flags again.';
  static const anotherMap = 'This map shows another place';
  static String mapOfNewEvent(String open) =>
      'None of the flags of "$open" are on it. Do you want to start a new '
      'event with this map? "$open" stays on the phone.';
  static String mapOfEvent(String event, String open) =>
      'It belongs to "$event". Do you want to open "$event" and load the map '
      'there? "$open" stays on the phone.';
  static const openEvent = 'Open it';
  static const mapWaits =
      'The map was not loaded, because the list has a problem. Ask for both '
      'again.';

  // Problems with the map file
  static const mapTooNew =
      'This map needs a newer Lampion. Install the new version first.';
  static const mapNotComplete =
      'Only a part of this file arrived. Ask for it again.';
  static const mapDamaged = 'This map file is damaged. Ask for a new one.';

  // Reading what is saved
  static const listNotRead =
      'The saved list could not be read. Nothing was deleted.\n\n'
      'Close the app and open it again. If that does not help, tap '
      '"$sendSaved" and send it to the organiser.';
  static const sendSaved = 'Send what is saved';
  static String cantShow(int flags) =>
      flags == 1 ? '1 flag can\'t be shown' : '$flags flags can\'t be shown';
  static const cantShowText =
      'Nothing was deleted. Tap "$sendSaved" and send it to the organiser.';
  static const later = 'Later';
  static const mapNotRead =
      'The saved map could not be read. Your flags are safe. '
      'Tap "$loadMap" and choose the map again.';

  // Sending the list
  static const send = 'Send the list';
  static const yourName = 'Your name';
  static const yourNameHelp = 'So everyone knows whose list it is.';
  static const share = 'Send';
  static const saveOnPhone = 'Save on this phone';
  static const flagsFile = 'flags';
  static const checkSent = 'Look in the other app: was the file really sent?';
  static String savedAs(String name) => 'Saved on this phone: $name';
  static String fromPhone(String name) => "This is $name's list";
  static const fromPhoneText =
      'It comes from a phone, so it belongs on the laptop. If you load it '
      'here, you may get an old plan.';
  static const loadAnyway = 'Load it anyway';
  static const notSent = 'The list was NOT sent';

  // Events
  static const events = 'Your events';
  static String version(String number) => 'Lampion $number';
  static const newEvent = 'New event';
  static const startNewEvent = 'Start a new event';
  static String loadFor(String event) => 'Load a file for "$event":';
  static const noName = 'Event without a map';
  static const open = '✔ Open now';
  static const changesNotSent = 'Not sent yet';
  static const delete = 'Delete';
  static String deleteTitle(String name) => 'Delete $name?';
  static const deleteText =
      'Its flags, map and photos are deleted from this phone. Photos are only '
      'here, because the list you send has no photos.';
  static const reallyDelete = 'Your work is not sent!';
  static String reallyDeleteText(String hung) =>
      '$hung. Nobody else has your last changes. If you delete this event, '
      'they are lost forever.';
  static const deleteForever = 'Delete forever';
  static const notDeleted = 'NOT deleted';
  static const eventsNotRead = 'Your events could not be read';
  static const notOpened = 'The event was NOT opened';
  static const notStarted = 'The new event was NOT started';

  // The map
  static String hung(int hung, int all) => 'Hung: $hung of $all';
  static const findMe = 'Find me';
  static const list = 'List';
  static const looking = 'Looking for your position...';
  static const outside = 'You are outside this map.';
  static String accuracy(int metres) => 'Your position: ±$metres m';
  static const gpsOff = 'GPS is off.';
  static const gpsNotAllowed = 'Lampion is not allowed to use GPS.';
  static const gpsNotExact = 'Turn on "precise location" for Lampion.';
  static const settings = 'Settings';
  static const whichFlag = 'Which flag?';
  static String flagOutside(String name) => '$name is outside this map.';

  // Moving a flag
  static const move = 'Move';
  static String moving(String name) => 'Move $name';
  static String fromPlan(double metres) => '${distance(metres)} from the plan';
  static const useMyPosition = 'Use my position';
  static const setHere = 'Put the flag here';
  static const crossOutside = 'The cross is outside the map.';
  static String moved(String name, double metres) =>
      '$name moved ${distance(metres)}';
  static const undo = 'Undo';
  static const notUndone = 'NOT undone';
  static const backToPlan = 'Back to the planned place';
  static const backToPlanTitle = 'Back to the plan?';
  static String backToPlanText(String name, double metres) =>
      '$name goes back to its planned place, ${distance(metres)} away.';
  static const yesBack = 'Yes, go back';

  // A new flag
  static const newFlag = 'New flag';
  static const shortCode = 'Code';
  static const note = 'Note (optional)';
  static const save = 'Save';
  static String crossFromGps(int metres) =>
      'GPS: ±$metres m. Is the cross wrong? Move the map.';
  static const crossByHand = 'The cross stays where you put it.';
  static String crossFromDraft(String time) =>
      'Not saved yet. The place is from $time.';
  static const gpsNotGood = 'GPS is not good here.';
  static const putCross = 'Put the cross in the right place.';
  static String savedCode(String code) => 'Saved: $code';
  static String alreadyOn(String code, Spot other) =>
      '$code is already on another flag'
      '${other.note.isEmpty ? '' : ': ${other.note}'}.';
  static const saveAnywayQuestion = 'Save anyway?';
  static const saveAnyway = 'Save anyway';
  static String isThis(Spot flag) => flag.note.isEmpty
      ? 'Is this ${flag.label}?'
      : 'Is this ${flag.label}, ${flag.note}?';
  static const isOneOfThese = 'Is it one of these?';
  static String yesHang(String name) => 'Yes, hang $name';
  static const noNewFlag = 'No, new flag';
  static const throwAwayTitle = 'Throw this flag away?';
  static const throwAwayText = 'It is not saved yet.';
  static const throwAway = 'Throw away';
  static const keepWriting = 'Go on typing';

  // One flag
  static const planned = 'Not hung yet';
  static const isHung = 'Hung';
  static const collected = 'Collected';
  static String distance(double metres) => metres < 1000
      ? '${metres.round()} m'
      : '${(metres / 1000).toStringAsFixed(1)} km';
  static String away(double metres) => '${distance(metres)} from you';
  static const back = 'Back';
  static const code = 'Code on the flag';
  static const hang = 'I hung it';
  static const saveCode = 'Save code';
  static const cancel = 'Cancel';
  static const noCode = 'No code';
  static const noCodeText = 'Type the letters on the flag.';
  static const repeatedCode = 'Repeated code';
  static const useAnyway = 'Use it anyway';
  static const change = 'Change it';
  static const changeCode = 'Change the code';
  static const flagNotSaved = 'NOT saved';
  static const saved = 'Saved';
  static String hungAt(String time) => 'hung at $time';
  static const noPosition = 'No position';
  static String position(int metres) => 'position ±$metres m';
  static const standStill = 'Stand still for a better position';
  static const measureAgain = 'I am at the flag: measure again';
  static const correctCode = 'Correct the code';
  static const notHung = 'Not hung';
  static const notHungTitle = 'Not hung?';
  static String notHungText(String name) =>
      '$name goes back to "not hung yet", without its code, time, position '
      'and photo. The phone keeps them in its history.';
  static const yesNotHung = 'Yes, not hung';
  static const keep = 'Keep';

  // GPS on the screen of a flag
  static const gpsSearching = 'GPS: searching...';
  static String gps(int metres) => 'GPS: ±$metres m';
  static const noPositionSaved = 'No position is saved now.';
  static const openSettings = 'Open settings';

  // Photos
  static const takePhoto = 'Take photo';
  static const takeNewPhoto = 'Take a new photo';
  static const thisPhotoNotSaved = 'The photo is NOT saved';
  static const photoSaved = 'Photo saved';
  static String photoSavedText(String? name) =>
      name == null ? 'Your photo is saved.' : 'Your photo of $name is saved.';
  static const photoNotSaved = 'A photo was NOT saved';

  // Mistakes in courses.csv
  static const notCourses = 'This file is not a list of courses.';
  static String mistakeInCourses(String mistake) =>
      'The courses have a mistake.\n\n$mistake';
  static const courseMissing = 'the course is missing.';
  static String noSuchSpot(String name) => "there is no spot called '$name'.";
  static String needsRole(String name) => '$name needs a role: PK, PS or PM.';
  static String twiceOnCourse(String name, String course) =>
      '$name is already on course $course.';
  static String decoyNeedsPk(String course, String name) =>
      "Course $course: $name needs the name of its PK in the column 'near'.";
}
