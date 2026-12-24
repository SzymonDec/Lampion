/// The texts that the user sees, in one place, so that the app can be
/// translated later. Texts from steps 1 and 2 are still in their own files.
abstract final class Texts {
  // Opening files
  static const openFiles = 'Open map and list';
  static const openMap = 'Open map';
  static const openList = 'Open list';
  static const start =
      'Choose spots.csv and phone-map.json, together or one after the other.';
  static const noMapYet = 'There is no map yet. Choose phone-map.json.';
  static const opening = 'Opening...';
  static const fileProblem = 'This file has a problem';
  static const notSaved = 'The file could not be opened and saved';
  static const listExists = 'There is already a list';
  static const listNotChanged = 'The saved list was not changed.';
  static const newIds = 'New ids';
  static String newIdsText(int n) =>
      '$n spots had no id, so this phone made new ones. If several phones '
      'will use this list, add the ids on the laptop first.';
  static const wrongMap = 'Is this the right map?';
  static const wrongMapText = 'None of your flags are on it.';

  // Problems with the map file
  static const notALampionMap = 'This is not a map made by Lampion.';
  static const mapTooNew = 'This map needs a newer version of the app.';
  static const mapNotComplete =
      'This map file is not complete. Send it to the phone again.';
  static const mapDamaged =
      'This map file is damaged. Make it again on the laptop.';

  // Reading what is saved
  static const listNotRead =
      'The saved list could not be read. Nothing was deleted. '
      'Close the app and open it again.';
  static const mapNotRead =
      'The saved map could not be read. Your flags are safe. '
      'Open the map file again.';

  // The map
  static String hung(int hung, int all) => 'Hung: $hung of $all';
  static const findMe = 'Find me';
  static const list = 'List';
  static const looking = 'Looking for your position...';
  static const outside = 'You are outside this map.';
  static String accuracy(int metres) => 'Your position: ±$metres m';
  static const gpsOff = 'GPS is off.';
  static const gpsNotAllowed = 'Lampion may not use GPS.';
  static const gpsNotExact = 'Turn on "precise location" for Lampion.';
  static const settings = 'Settings';
  static const whichFlag = 'Which flag?';
  static String flagOutside(String name) => '$name is outside this map.';

  // One flag
  static const planned = 'Not hung yet';
  static const isHung = 'Hung';
  static const collected = 'Collected';
  static String away(double metres) => metres < 1000
      ? '${metres.round()} m from you'
      : '${(metres / 1000).toStringAsFixed(1)} km from you';
  static const back = 'Back';

  // Photos
  static const photoSaved = 'Photo saved';
  static String photoSavedText(String name) => 'Your photo of $name is saved.';
  static const photoNotSaved = 'A photo was NOT saved';
}
