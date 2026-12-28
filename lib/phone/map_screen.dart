import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'buttons.dart';
import 'camera.dart';
import 'dialogs.dart';
import '../core/changes.dart';
import '../core/event_map.dart';
import 'events_screen.dart';
import 'flag_screen.dart';
import 'gps.dart';
import 'inbox.dart';
import 'list_screen.dart';
import 'map_view.dart';
import 'move_screen.dart';
import 'my_position.dart';
import '../core/new_flag.dart';
import 'new_flag_screen.dart';
import 'safety_copy.dart';
import 'send_dialog.dart';
import 'sender.dart';
import '../core/spot.dart';
import 'spot_store.dart';
import '../core/spots_csv.dart';
import '../core/texts.dart';

/// Lets the user choose one or more files. Empty if they change their mind.
Future<List<Uint8List>> pickEventFiles() async {
  // Android doesn't always recognise .csv files, so we show every file.
  final files = await FilePicker.pickFiles();
  return [for (final file in files) await file.readAsBytes()];
}

/// A title and a text.
typedef _Message = (String, String);

/// The first screen: the map with the flags, and buttons below it.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    required this.store,
    this.gps = const Gps(),
    this.camera = const Camera(),
    this.sender = const Sender(),
    this.inbox = const Inbox(),
    this.safetyCopy = const SafetyCopy(),
    this.pickFiles = pickEventFiles,
    this.readMapFile = readMapInBackground,
  });

  final SpotStore store;
  final Gps gps;
  final Camera camera;
  final Sender sender;
  final Inbox inbox;
  final SafetyCopy safetyCopy;

  /// Tests replace these two, because they can't use the phone's file window
  /// or work in the background.
  final Future<List<Uint8List>> Function() pickFiles;
  final Future<MapFile> Function(Uint8List bytes) readMapFile;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  /// Every saved spot. The list screen listens to it too.
  final _spots = ValueNotifier<List<Spot>>([]);
  SavedMap? _map;

  /// The event that is open now, or null if nothing is in it yet.
  SavedEvent? _event;
  bool _hasOthers = false;

  /// What the last copy had in it, so that we don't write the same again.
  String _copied = '';

  /// The events whose unreadable flags the user knows about.
  final _told = <int>{};

  bool _loading = true;
  bool _listFailed = false;
  bool _mapFailed = false;

  /// True while files are being opened, so a second tap does nothing.
  bool _opening = false;

  /// True while a file waits for an answer, so nothing looks busy.
  bool _asking = false;

  /// A file from another app that must wait for a moment.
  Uint8List? _arrived;

  late final _me = MyPosition(widget.gps);
  final _mapView = GlobalKey<MapViewState>();
  String? _chosenId;

  /// True while a flag is being added, so a second tap does nothing.
  bool _adding = false;

  /// How many screens are on top of the map. GPS rests until they are closed.
  int _screensAbove = 0;

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onPause: _me.stop,
      onResume: () => _watchMe(ask: _me.problem == GpsProblem.off),
    );
    widget.inbox.listen(_openArrived);
    _start();
  }

  @override
  void dispose() {
    widget.inbox.listen(null);
    _lifecycle.dispose();
    _me.dispose();
    _spots.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    await _loadSpots();
    await _loadMap();
    if (!mounted) return;
    setState(() => _loading = false);
    unawaited(_watchMe(ask: true));
    await _saveLostPhoto();
    await _tellUnreadable();
    await _openArrived();
    await _goOnWithNewFlag();
  }

  /// Shows what is in the database, so every flag on the screen is saved.
  Future<void> _loadSpots() async {
    try {
      final spots = await widget.store.load();
      final events = await widget.store.events();
      if (!mounted) return;
      setState(() {
        _spots.value = spots;
        _event = events.where((e) => e.isOpen).firstOrNull;
        _hasOthers = events.any((e) => !e.isOpen);
      });
      unawaited(_copy());
    } catch (e) {
      debugPrint('Could not read the saved list: $e');
      if (mounted) setState(() => _listFailed = true);
    }
  }

  /// Says once for each event that some of its flags can't be shown.
  Future<void> _tellUnreadable() async {
    final event = _event;
    if (!mounted || event == null || event.unreadable == 0) return;
    if (!_told.add(event.id)) return;
    final send = await askUser(
      context,
      title: Texts.cantShow(event.unreadable),
      text: Texts.cantShowText,
      yes: Texts.sendSaved,
      no: Texts.later,
    );
    if (send) await _sendSaved();
  }

  /// Sends the whole database, for when Lampion can't read it any more.
  Future<void> _sendSaved() async {
    try {
      final files = await widget.store.files();
      final sent = await widget.sender.shareFiles(files);
      if (sent && mounted) _showShortly(Texts.checkSent);
    } catch (e) {
      await _showMessage(Texts.notSent, Texts.tryAgain(e));
    }
  }

  Future<void> _loadMap() async {
    try {
      final map = await widget.store.loadMap();
      if (!mounted) return;
      setState(() {
        _map = map;
        _mapFailed = false;
      });
    } catch (e) {
      debugPrint('Could not read the saved map: $e');
      if (!mounted) return;
      setState(() {
        // The old map may belong to another event.
        _map = null;
        _mapFailed = true;
      });
    }
  }

  /// Follows the user, but only while the map is on the screen.
  Future<void> _watchMe({required bool ask}) async {
    if (_map != null && _screensAbove == 0) await _me.start(ask: ask);
  }

  /// Android may close Lampion while the camera is open. The photo is then
  /// waiting for us at the next start.
  Future<void> _saveLostPhoto() async {
    final String? id;
    try {
      id = await widget.store.startedPhoto();
    } catch (e) {
      // The screen says already that nothing can be read. A photo may still be
      // waiting at the next start.
      debugPrint('Could not look for a lost photo: $e');
      return;
    }
    if (id == null) return;
    try {
      final photo = await widget.camera.lostPhoto();
      if (photo == null) {
        await widget.store.cancelPhoto();
        return;
      }
      await widget.store.savePhoto(id, photo);
      // The flag may be in another event, or be unreadable.
      final flag = _spots.value.where((s) => s.id == id).firstOrNull;
      await _showMessage(Texts.photoSaved, Texts.photoSavedText(flag?.label));
    } catch (e) {
      debugPrint('Could not save the lost photo: $e');
      await _showMessage(Texts.photoNotSaved, Texts.tryAgain(e));
    }
  }

  /// If the app closed while the user was adding a flag, they go on there.
  Future<void> _goOnWithNewFlag() async {
    final draft = await _loadNewFlagDraft();
    if (draft == null) return;
    // The map must be drawn first, because the new screen starts from it.
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && _canAdd && _screensAbove == 0) await _addFlag(draft);
  }

  Future<FlagDraft?> _loadNewFlagDraft() async {
    try {
      final draft = await widget.store.loadDraft(newFlagDraft);
      return draft == null ? null : FlagDraft.fromJson(draft);
    } catch (e) {
      debugPrint('Could not read the draft: $e');
      return null;
    }
  }

  // ---------- Opening files ----------

  /// Opens the file that the user tapped in another app, such as WhatsApp.
  Future<void> _openArrived() async {
    try {
      _arrived = await widget.inbox.take() ?? _arrived;
    } catch (e) {
      await _showMessage(Texts.notSaved, Texts.tryAgain(e));
    }
    final file = _arrived;
    // If the app is busy, it comes back here when it is ready.
    if (file == null || !mounted || _loading || _opening || _listFailed) return;
    _arrived = null;
    // What was typed on another screen is kept as a draft.
    Navigator.popUntil(context, (screen) => screen.isFirst);
    await _openFiles(() async => [file]);
  }

  /// Opens the files that [getFiles] gives. [wanted] is what the button said.
  /// Every file is known by its contents, so a wrong one is no problem.
  Future<void> _openFiles(
    Future<List<Uint8List>> Function() getFiles, [
    FileKind? wanted,
  ]) async {
    if (_opening) return;
    setState(() => _opening = true);
    // Shown at the end, when everything is saved.
    final messages = <_Message>[];
    final loaded = <FileKind>{};
    try {
      final maps = <MapFile>[];
      // Each list, and the map file it was in.
      final lists = <(Uint8List, MapFile?)>[];
      for (final bytes in await getFiles()) {
        if (!looksLikeMap(bytes)) {
          lists.add((bytes, null));
          continue;
        }
        await _openFile(messages, () async {
          final file = await widget.readMapFile(bytes);
          maps.add(file);
          if (file.list case final list?) lists.add((list, file));
        });
      }
      // The lists come first, because a list says which event it is.
      var listsAreGood = true;
      for (final (bytes, from) in lists) {
        if (!await _openFile(messages, () async {
          if (await _openListFile(bytes, from, messages)) {
            loaded.add(FileKind.flags);
          } else {
            maps.remove(from); // it is as old as its list
          }
        })) {
          listsAreGood = false;
        }
      }
      for (final file in maps) {
        // This map may belong to the event of the list that failed.
        if (!listsAreGood && _flags.isNotEmpty) {
          messages.add((Texts.fileProblem, Texts.mapWaits));
        } else {
          await _openFile(messages, () async {
            if (await _openMapFile(file)) loaded.add(FileKind.map);
          });
        }
      }
    } catch (e) {
      messages.add((Texts.notSaved, Texts.tryAgain(e)));
    }
    if (!mounted) return;
    setState(() => _opening = false);
    unawaited(_copy());
    unawaited(_watchMe(ask: true));
    final failed = messages.any((m) => m.$1 == Texts.fileProblem);
    if (wanted != null &&
        !failed &&
        loaded.isNotEmpty &&
        !loaded.contains(wanted)) {
      final isMap = wanted == FileKind.map;
      messages.insert(0, (
        isMap ? Texts.notAMap : Texts.notFlags,
        isMap ? Texts.notAMapText : Texts.notFlagsText,
      ));
    }
    for (final (title, text) in messages) {
      await _showMessage(title, text);
    }
    if (messages.isEmpty && loaded.isNotEmpty && mounted) {
      _showShortly(Texts.loaded(_eventName));
    }
    await _tellUnreadable();
    await _openArrived();
  }

  /// Opens one file. False if it failed, and then [messages] says why. One
  /// bad file must not stop the other one.
  Future<bool> _openFile(
    List<_Message> messages,
    Future<void> Function() open,
  ) async {
    try {
      await open();
      return true;
    } on SpotsFileException catch (e) {
      messages.add((Texts.fileProblem, e.message));
    } on MapFileException catch (e) {
      messages.add((Texts.fileProblem, e.message));
    } catch (e) {
      messages.add((Texts.notSaved, Texts.tryAgain(e)));
    }
    return false;
  }

  Future<bool> _askAboutFile({
    required String title,
    required String text,
    required String yes,
  }) async {
    if (!mounted) return false;
    setState(() => _asking = true);
    final answer = await askUser(
      context,
      title: title,
      text: text,
      yes: yes,
      no: Texts.cancel,
    );
    if (mounted) setState(() => _asking = false);
    return answer;
  }

  /// False if the user doesn't want this list after all, or if it is too old.
  /// [from] is the map file that the list was in.
  Future<bool> _openListFile(
    Uint8List bytes,
    MapFile? from,
    List<_Message> messages,
  ) async {
    final file = readSpots(bytes);
    if (file.sentBy.isNotEmpty) {
      final sure = await _askAboutFile(
        title: Texts.fromPhone(file.sentBy),
        text: Texts.fromPhoneText,
        yes: Texts.loadAnyway,
      );
      if (!sure) return false;
    }
    final hadFlags = _flags.isNotEmpty;
    final (:merged, :another) = await widget.store.saveList(
      file.spots,
      eventId: from?.eventId ?? file.eventId,
      seen: from?.seen,
    );
    await _loadEvent();
    if (file.newIds > 0) {
      messages.add((Texts.newIds, Texts.newIdsText));
    }
    if (another && hadFlags) {
      messages.add((Texts.otherEvent, Texts.otherEventText));
    }
    if (merged == null) {
      messages.add((Texts.olderList, Texts.olderListText));
      return false;
    }
    final unknown = file.spots.where((s) => s.isUnknown).length;
    if (unknown > 0) {
      messages.add((Texts.newerNeeded, Texts.newerNeededText(unknown)));
    }
    final (:spots, :added, :removed, :movedByBoth) = merged;
    final hasNew = added > 0 && added < spots.length;
    if (hasNew || removed.isNotEmpty || movedByBoth.isNotEmpty) {
      messages.add((
        Texts.updated,
        Texts.updatedText(added, removed, movedByBoth),
      ));
    }
    // The map may have been opened before the list.
    if (_map case final map? when from == null && !_isRightMap(map.map)) {
      messages.add((Texts.wrongMap, Texts.wrongMapText));
    }
    return true;
  }

  /// False if the user doesn't want this map after all.
  Future<bool> _openMapFile(MapFile file) async {
    final id = file.eventId;
    final isOurs = id.isNotEmpty && id == _event?.eventId;
    if (!isOurs && !_isRightMap(file.map)) {
      // Never put the map of one event under the flags of another one. The id
      // says which event it is. An older file has none, so we look at the place.
      final others = (await widget.store.events()).where((e) => !e.isOpen);
      final other =
          others.where((e) => id.isNotEmpty && e.eventId == id).firstOrNull ??
          others.where((e) => _shows(file.map, flagsOf(e.spots))).firstOrNull;
      final sure = await _askAboutFile(
        title: Texts.anotherMap,
        text: other == null
            ? Texts.mapOfNewEvent(_eventName)
            : Texts.mapOfEvent(nameOf(other), _eventName),
        yes: other == null ? Texts.newEvent : Texts.openEvent,
      );
      if (!sure) return false;
      other == null
          ? await widget.store.newEvent()
          : await widget.store.openEvent(other.id);
      await _loadEvent();
    }
    await widget.store.saveMap(file.map, file.jpeg, eventId: id);
    await _loadMap();
    return true;
  }

  /// A map of another place would look like a map without flags.
  bool _isRightMap(EventMap map) => _flags.isEmpty || _shows(map, _flags);

  bool _shows(EventMap map, List<Spot> flags) =>
      flags.any((f) => map.contains(f.place.lat, f.place.lon));

  /// Shows the event that is open now. It may be another one than before.
  Future<void> _loadEvent() async {
    _chosenId = null;
    // An old "Undo" would put the old flag back over the new list.
    if (mounted) ScaffoldMessenger.of(context).clearSnackBars();
    await _loadSpots();
    await _loadMap();
  }

  Future<void> _openEvents() async {
    final wanted = await _push<FileKind>(EventsScreen(store: widget.store));
    await _loadEvent();
    if (mounted) await _watchMe(ask: false);
    if (wanted != null) await _openFiles(widget.pickFiles, wanted);
    await _tellUnreadable();
  }

  Future<void> _send() async {
    try {
      final last = await widget.store.loadDraft(senderDraft);
      if (!mounted) return;
      final choice = await askHowToSend(context, '${last?['name'] ?? ''}');
      if (choice == null) return;
      final me = {'name': choice.name, 'phone': '${last?['phone'] ?? newId()}'};
      await widget.store.saveDraft(senderDraft, me);
      final event = (await widget.store.events()).firstWhere((e) => e.isOpen);
      final spots = event.spots;
      final name = '${_fileName(event)}-${cleanFileName(choice.name)}.csv';
      final file = await _listToSend(event, choice.name, me['phone']!);
      final sent = choice.share
          ? await widget.sender.share(name, file)
          : await widget.sender.save(name, file);
      if (!sent) return;
      try {
        await widget.store.markSent(writeSpots(spots));
      } catch (e) {
        // The list was sent. It only says "not sent yet" for longer.
        debugPrint('Could not remember that the list was sent: $e');
      }
      await _loadSpots();
      if (mounted) {
        _showShortly(choice.share ? Texts.checkSent : Texts.savedAs(name));
      }
    } catch (e) {
      await _showMessage(Texts.notSent, Texts.tryAgain(e));
    }
  }

  String _fileName(SavedEvent event) {
    final name = cleanFileName(event.name);
    return name.isEmpty ? Texts.flagsFile : name;
  }

  /// The list as the laptop needs it, see docs/event-format.md.
  Future<Uint8List> _listToSend(
    SavedEvent event,
    String name,
    String phone,
  ) async {
    final (:eventId, :log, :changes) = await widget.store.loadLog(
      event.id,
      name,
    );
    return writeSpots(
      event.spots,
      sent: {
        'sent_by': name,
        'sent_at': timeWithOffset(DateTime.now()),
        'sent_from': log.isEmpty ? phone : log,
        if (eventId.isNotEmpty) 'event_id': eventId,
      },
      changes: log.isEmpty ? null : changesInRows(changes, event.spots.length),
    );
  }

  /// Keeps a second copy of the list outside the app, after every change.
  Future<void> _copy() async {
    final event = _event;
    // While files are opened, the event may not have its map and name yet.
    if (event == null || _opening) return;
    try {
      final list = '${event.id} ${utf8.decode(writeSpots(event.spots))}';
      if (event.spots.isEmpty || list == _copied) return;
      _copied = list;
      final me = await widget.store.loadDraft(senderDraft);
      // Without a name there is no log in it: what was sent never changes.
      final file = me == null
          ? writeSpots(event.spots)
          : await _listToSend(event, '${me['name']}', '${me['phone']}');
      final name = '${_fileName(event)}-copy-${event.id}.csv';
      await widget.safetyCopy.keep(name, file);
    } catch (e) {
      debugPrint('Could not make the copy: $e');
    }
  }

  // ---------- Buttons and flags ----------

  void _findMe() {
    final fix = _me.fix;
    if (fix == null) {
      _showShortly(Texts.looking);
    } else if (!_map!.map.contains(fix.lat, fix.lon)) {
      _showShortly(Texts.outside);
    } else {
      _mapView.currentState?.centre(fix.lat, fix.lon);
    }
  }

  /// Opens a screen on top of the map. GPS rests, or works for that screen.
  Future<T?> _push<T>(Widget screen) async {
    _screensAbove++;
    _me.stop();
    final result = await _pushWithGps<T>(screen);
    _screensAbove--;
    if (mounted) await _watchMe(ask: false);
    return result;
  }

  /// Opens a screen that uses the same GPS as the map. So it knows at once
  /// where the user is.
  Future<T?> _pushWithGps<T>(Widget screen) {
    // An old "Undo" must not be there when more has changed.
    ScaffoldMessenger.of(context).clearSnackBars();
    return Navigator.push(
      context,
      MaterialPageRoute<T>(builder: (_) => screen),
    );
  }

  Future<void> _openList() =>
      _push(ListScreen(spots: _spots, onTap: _onTapInList));

  Future<void> _openFlag(Spot flag) async {
    final move = await _push<bool>(
      FlagScreen(
        flag: flag,
        store: widget.store,
        gps: widget.gps,
        camera: widget.camera,
        canMove: _map != null,
      ),
    );
    await _loadSpots();
    if ((move ?? false) && mounted) await _moveFlag(flag.id);
  }

  // ---------- Moving a flag and adding a new one ----------

  bool get _canAdd => _map != null && _flags.isNotEmpty;

  /// The part of the map that the user is looking at.
  MapMiddle? get _middle => _mapView.currentState?.middle;

  Future<void> _moveFlag(String id) async {
    // The list may be open. The user wants to see the flag on the map later.
    Navigator.popUntil(context, (screen) => screen.isFirst);
    final map = _map;
    final middle = _middle;
    if (map == null || middle == null) return;
    final flag = _spots.value.firstWhere((s) => s.id == id);
    final onMap = map.map.contains(flag.place.lat, flag.place.lon);
    final moved = await _pushWithGps<bool>(
      MoveScreen(
        flag: flag,
        others: [
          for (final f in _onMap)
            if (f.id != id) f,
        ],
        store: widget.store,
        map: map,
        me: _me,
        start: (place: onMap ? flag.place : middle.place, zoom: middle.zoom),
      ),
    );
    if (!(moved ?? false)) return;
    await _loadSpots();
    if (!mounted) return;
    final now = _spots.value.firstWhere((s) => s.id == id);
    final metres = metresBetween(
      flag.place.lat,
      flag.place.lon,
      now.place.lat,
      now.place.lon,
    );
    _showChanged(
      now,
      Texts.moved(now.label, metres),
      undo: () => widget.store.update(id, (_) => flag),
    );
  }

  Future<void> _newFlag() async {
    if (_opening) return;
    final draft = await _loadNewFlagDraft();
    if (mounted) await _addFlag(draft);
  }

  Future<void> _addFlag(FlagDraft? draft) async {
    final map = _map;
    final middle = _middle;
    if (_adding || map == null || middle == null) return;
    _adding = true;
    final saved = await _pushWithGps<SavedFlag>(
      NewFlagScreen(
        flags: _onMap,
        store: widget.store,
        map: map,
        me: _me,
        start: middle,
        draft: draft,
      ),
    );
    _adding = false;
    if (saved == null) return;
    await _loadSpots();
    if (!mounted) return;
    final (:flag, :before) = saved;
    _showChanged(
      flag,
      Texts.savedCode(flag.code),
      undo: () => before == null
          ? widget.store.hide(flag.id)
          : widget.store.update(flag.id, (_) => before),
    );
  }

  /// Shows a flag that just changed, with "Undo" for 10 seconds.
  void _showChanged(
    Spot flag,
    String text, {
    required Future<void> Function() undo,
  }) {
    setState(() => _chosenId = flag.id);
    _mapView.currentState?.centre(flag.place.lat, flag.place.lon);
    final messenger = ScaffoldMessenger.of(context)..clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 10),
        content: Row(
          children: [
            Expanded(child: Text(text, style: const TextStyle(fontSize: 22))),
            FilledButton(
              onPressed: () {
                messenger.clearSnackBars();
                _undo(undo);
              },
              style: FilledButton.styleFrom(
                minimumSize: const Size(112, 60),
                textStyle: const TextStyle(fontSize: 22),
              ),
              child: const Text(Texts.undo),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _undo(Future<void> Function() undo) async {
    try {
      await undo();
    } catch (e) {
      await _showMessage(Texts.notUndone, Texts.tryAgain(e));
    }
    await _loadSpots();
  }

  /// Shows the flag on the map. If the map can't show it, opens the flag
  /// itself, so that it can always be hung.
  void _onTapInList(Spot flag) {
    final map = _map?.map;
    final (:lat, :lon) = flag.place;
    if (flag.kind != Kind.flag && !(map?.contains(lat, lon) ?? false)) {
      // A start or finish has no page of its own.
      _showShortly(
        map == null ? Texts.noMapYet : Texts.flagOutside(flag.label),
      );
    } else if (map == null) {
      _openFlag(flag);
    } else if (!map.contains(lat, lon)) {
      // The message comes second, because opening a screen clears them.
      _openFlag(flag);
      _showShortly(Texts.flagOutside(flag.label));
    } else {
      Navigator.pop(context);
      setState(() => _chosenId = flag.id);
      _mapView.currentState?.centre(lat, lon);
    }
  }

  Future<void> _onTapOnMap(List<Spot> flags) async {
    // The second tap of a double tap in the list, which is just closing.
    final above = ModalRoute.of(context)?.secondaryAnimation;
    if (above?.isAnimating ?? false) return;
    setState(() => _chosenId = null);
    if (flags.isEmpty) return;
    final flag = flags.length == 1 ? flags.single : await _askWhich(flags);
    if (flag != null && mounted) await _openFlag(flag);
  }

  /// Two flags are close together. Which one did the user mean?
  Future<Spot?> _askWhich(List<Spot> flags) => showModalBottomSheet<Spot>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(Texts.whichFlag, style: TextStyle(fontSize: 22)),
          ),
          for (final flag in flags)
            FlagRow(flag, onTap: () => Navigator.pop(context, flag)),
        ],
      ),
    ),
  );

  Future<void> _showMessage(String title, String text) async {
    if (mounted) await showMessage(context, title, text);
  }

  void _showShortly(String text) => showShortly(context, text);

  // ---------- What is on the screen ----------

  List<Spot> get _flags => flagsOf(_spots.value);

  /// Start and finish come first, so that the flags are drawn above them.
  List<Spot> get _onMap => [...startsAndFinishes(_spots.value), ..._flags];

  /// The map brings the name of the event, because a list has none.
  String get _eventName => switch (_map?.map.name) {
    final name? when name.isNotEmpty => name,
    _ when _spots.value.isEmpty && _map == null => Texts.newEvent,
    _ => Texts.noName,
  };

  @override
  Widget build(BuildContext context) {
    final ready = !_loading && !_listFailed;
    return Scaffold(
      // The keyboard of the flag screen must not squeeze the map below it.
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        toolbarHeight: 72,
        title: ready ? _title() : const Text('Lampion'),
        actions: [
          if (ready && !_opening && _flags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.tonalIcon(
                onPressed: _send,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 56),
                  textStyle: const TextStyle(fontSize: 20),
                ),
                icon: const Icon(Icons.send),
                label: const Text(Texts.share),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _listFailed
            // Nothing to load here: there may be a list that we can't see.
            ? _Explanation(
                Texts.listNotRead,
                button: BigButton(text: Texts.sendSaved, onPressed: _sendSaved),
              )
            : Column(
                children: [
                  if (_opening && !_asking) const LinearProgressIndicator(),
                  Expanded(child: _map == null ? _withoutMap() : _withMap()),
                ],
              ),
      ),
      floatingActionButton: ready && _canAdd
          ? SizedBox(
              height: 72,
              child: FloatingActionButton.extended(
                onPressed: _newFlag,
                icon: const Icon(Icons.add, size: 32),
                label: const Text(
                  Texts.newFlag,
                  style: TextStyle(fontSize: 24),
                ),
              ),
            )
          : null,
      // Short messages appear above this bar, not on top of the buttons.
      bottomNavigationBar: ready ? SafeArea(child: _buttons()) : null,
    );
  }

  /// The name of the event. A tap shows the other events and loads files.
  Widget _title() => InkWell(
    onTap: _opening ? null : _openEvents,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _eventName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (_flags.isNotEmpty)
                  // Large text on a small phone must still fit in one line.
                  FittedBox(
                    child: Text(
                      hungText(_flags),
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
              ],
            ),
          ),
          const Icon(Icons.arrow_drop_down, size: 40),
        ],
      ),
    ),
  );

  Widget _withoutMap() => _opening
      ? const _Explanation(Texts.opening)
      : _mapFailed
      ? const _Explanation(Texts.mapNotRead)
      : _flags.isEmpty
      ? _Explanation(
          [
            Texts.loadMapFirst,
            if (_hasOthers) Texts.othersAreSafe,
          ].join('\n\n'),
          title: Texts.step1,
        )
      : const _Explanation(Texts.loadMapNow, title: Texts.step2);

  Widget _withMap() => Column(
    children: [
      ListenableBuilder(listenable: _me, builder: (_, _) => _aboutMe()),
      Expanded(
        child: ClipRect(
          child: ColoredBox(
            color: Colors.white,
            child: MapView(
              key: _mapView,
              saved: _map!,
              flags: _onMap,
              me: _me,
              chosenId: _chosenId,
              onTap: _onTapOnMap,
            ),
          ),
        ),
      ),
    ],
  );

  /// One line above the map: what GPS knows, or what the user can do.
  Widget _aboutMe() {
    if (_flags.isEmpty) return const _NextStep(Texts.loadFlagsNow);
    final event = _event;
    if (event != null &&
        !event.isSent &&
        event.unreadable == 0 &&
        _flags.every((f) => f.status != Status.planned)) {
      return const _NextStep(Texts.allHung);
    }
    final problem = _me.problem;
    final fix = _me.fix;
    final text = switch (problem) {
      GpsProblem.off => Texts.gpsOff,
      GpsProblem.notAllowed => Texts.gpsNotAllowed,
      GpsProblem.notExact => Texts.gpsNotExact,
      null when fix == null => Texts.looking,
      null when !_map!.map.contains(fix!.lat, fix.lon) => Texts.outside,
      null => Texts.accuracy(fix!.accuracy.round()),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 18))),
          if (problem != null)
            TextButton(
              onPressed: () => widget.gps.openSettings(problem),
              child: const Text(Texts.settings, style: TextStyle(fontSize: 18)),
            ),
        ],
      ),
    );
  }

  Widget _buttons() {
    final hasList = _flags.isNotEmpty;
    final hasMap = _map != null;
    void Function()? load(FileKind kind) =>
        _opening ? null : () => _openFiles(widget.pickFiles, kind);
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        spacing: 8,
        children: [
          if (!hasMap)
            WideButton(Texts.loadMap, load(FileKind.map))
          else if (!hasList)
            WideButton(Texts.loadFlags, load(FileKind.flags))
          else
            WideButton(Texts.findMe, _findMe),
          if (hasList) WideButton(Texts.list, _openList),
        ],
      ),
    );
  }
}

/// What to do now, in large letters above the map.
class _NextStep extends StatelessWidget {
  const _NextStep(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    // It is large already. Even larger would leave no room for the map.
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Text(
        text,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
      ),
    ),
  );
}

class _Explanation extends StatelessWidget {
  const _Explanation(this.text, {this.title, this.button});

  final String text;
  final String? title;
  final Widget? button;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 16,
        children: [
          if (title case final title?)
            Text(
              title,
              style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
            ),
          Text(text, style: const TextStyle(fontSize: 22)),
          ?button,
        ],
      ),
    ),
  );
}
