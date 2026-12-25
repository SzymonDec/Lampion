import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'camera.dart';
import 'dialogs.dart';
import 'event_map.dart';
import 'events_screen.dart';
import 'flag_screen.dart';
import 'gps.dart';
import 'list_screen.dart';
import 'map_view.dart';
import 'move_screen.dart';
import 'my_position.dart';
import 'new_flag.dart';
import 'new_flag_screen.dart';
import 'send_dialog.dart';
import 'sender.dart';
import 'spot.dart';
import 'spot_store.dart';
import 'spots_csv.dart';
import 'texts.dart';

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
    this.pickFiles = pickEventFiles,
    this.readMapFile = readMapInBackground,
  });

  final SpotStore store;
  final Gps gps;
  final Camera camera;
  final Sender sender;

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

  bool _loading = true;
  bool _listFailed = false;
  bool _mapFailed = false;

  /// True while files are being opened, so a second tap does nothing.
  bool _opening = false;

  /// True while a file waits for an answer, so nothing looks busy.
  bool _asking = false;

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
    _start();
  }

  @override
  void dispose() {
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
    await _goOnWithNewFlag();
  }

  /// Shows what is in the database, so every flag on the screen is saved.
  Future<void> _loadSpots() async {
    try {
      final spots = await widget.store.load();
      if (mounted) setState(() => _spots.value = spots);
    } catch (e) {
      debugPrint('Could not read the saved list: $e');
      if (mounted) setState(() => _listFailed = true);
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
    try {
      final id = await widget.store.startedPhoto();
      if (id == null) return;
      final photo = await widget.camera.lostPhoto();
      if (photo == null) {
        await widget.store.cancelPhoto();
        return;
      }
      await widget.store.savePhoto(id, photo);
      final name = _spots.value.firstWhere((s) => s.id == id).label;
      await _showMessage(Texts.photoSaved, Texts.photoSavedText(name));
    } catch (e) {
      debugPrint('Could not save the lost photo: $e');
      await _showMessage(Texts.photoNotSaved, '$e');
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

  Future<void> _openFiles() async {
    if (_opening) return;
    setState(() => _opening = true);
    // Shown at the end, when everything is saved.
    final messages = <_Message>[];
    try {
      final files = await widget.pickFiles();
      final (maps, lists) = (
        files.where(looksLikeMap),
        files.where((file) => !looksLikeMap(file)),
      );
      // The lists come first, because a list says which event it is.
      var listsAreGood = true;
      for (final bytes in lists) {
        if (!await _openFile(_openListFile, bytes, messages)) {
          listsAreGood = false;
        }
      }
      for (final bytes in maps) {
        // This map may belong to the event of the list that failed.
        if (!listsAreGood && _flags.isNotEmpty) {
          messages.add((Texts.fileProblem, Texts.mapWaits));
        } else {
          await _openFile(_openMapFile, bytes, messages);
        }
      }
    } catch (e) {
      messages.add((Texts.notSaved, '$e'));
    }
    if (!mounted) return;
    setState(() => _opening = false);
    unawaited(_watchMe(ask: true));
    for (final (title, text) in messages) {
      await _showMessage(title, text);
    }
  }

  /// Opens one file. False if it failed, and then [messages] says why. One
  /// bad file must not stop the other one.
  Future<bool> _openFile(
    Future<void> Function(Uint8List bytes, List<_Message> messages) open,
    Uint8List bytes,
    List<_Message> messages,
  ) async {
    try {
      await open(bytes, messages);
      return true;
    } on SpotsFileException catch (e) {
      messages.add((Texts.fileProblem, e.message));
    } on MapFileException catch (e) {
      messages.add((Texts.fileProblem, e.message));
    } catch (e) {
      messages.add((Texts.notSaved, '$e'));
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

  Future<void> _openListFile(Uint8List bytes, List<_Message> messages) async {
    final file = readSpots(bytes);
    if (file.sentBy.isNotEmpty) {
      final sure = await _askAboutFile(
        title: Texts.fromPhone(file.sentBy),
        text: Texts.fromPhoneText,
        yes: Texts.loadAnyway,
      );
      if (!sure) return;
    }
    final (:merged, :another) = await widget.store.saveList(file.spots);
    await _loadEvent();
    if (file.newIds > 0) {
      messages.add((Texts.newIds, Texts.newIdsText(file.newIds)));
    }
    if (another) messages.add((Texts.otherEvent, Texts.otherEventText));
    final (:spots, :added, :removed, :movedByBoth) = merged;
    if (added < spots.length || removed.isNotEmpty) {
      messages.add((
        Texts.updated,
        Texts.updatedText(added, removed, movedByBoth),
      ));
    }
    // The map may have been opened before the list.
    if (_map case final map? when !_isRightMap(map.map)) {
      messages.add((Texts.wrongMap, Texts.wrongMapText));
    }
  }

  Future<void> _openMapFile(Uint8List bytes, List<_Message> messages) async {
    final file = await widget.readMapFile(bytes);
    if (!_isRightMap(file.map)) {
      messages.add((Texts.wrongMap, Texts.mapNotOpened));
      return;
    }
    await widget.store.saveMap(file.map, file.jpeg);
    await _loadMap();
  }

  /// A map of another place would look like a map without flags.
  bool _isRightMap(EventMap map) =>
      _flags.isEmpty ||
      _flags.any((f) => map.contains(f.place.lat, f.place.lon));

  // ---------- Events and sending ----------

  /// Shows the event that is open now. It may be another one than before.
  Future<void> _loadEvent() async {
    _chosenId = null;
    // An old "Undo" would put the old flag back over the new list.
    if (mounted) ScaffoldMessenger.of(context).clearSnackBars();
    await _loadSpots();
    await _loadMap();
  }

  Future<void> _openEvents() async {
    await _push<void>(EventsScreen(store: widget.store));
    await _loadEvent();
    if (mounted) await _watchMe(ask: false);
  }

  Future<void> _send() async {
    try {
      final last = await widget.store.loadDraft(senderDraft);
      if (!mounted) return;
      final choice = await askHowToSend(context, '${last?['name'] ?? ''}');
      if (choice == null) return;
      final me = {'name': choice.name, 'phone': '${last?['phone'] ?? newId()}'};
      await widget.store.saveDraft(senderDraft, me);
      final map = cleanFileName(_map?.map.name ?? '');
      final event = map.isEmpty ? Texts.flagsFile : map;
      final name = '$event-${cleanFileName(choice.name)}.csv';
      final spots = await widget.store.load();
      final file = writeSpots(
        spots,
        sent: {
          'sent_by': choice.name,
          'sent_at': timeWithOffset(DateTime.now()),
          'sent_from': me['phone']!,
        },
      );
      final sent = choice.share
          ? await widget.sender.share(name, file)
          : await widget.sender.save(name, file);
      if (!sent) return;
      await widget.store.markSent(writeSpots(spots));
      if (mounted) {
        _showShortly(choice.share ? Texts.checkSent : Texts.savedAs(name));
      }
    } catch (e) {
      await _showMessage(Texts.notSent, '$e');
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
      await _showMessage(Texts.notUndone, '$e');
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

  @override
  Widget build(BuildContext context) {
    final ready = !_loading && !_listFailed;
    return Scaffold(
      // The keyboard of the flag screen must not squeeze the map below it.
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: Text(_flags.isEmpty ? 'Lampion' : hungText(_flags)),
        actions: [
          if (ready && !_opening)
            PopupMenuButton<void>(
              iconSize: 32,
              itemBuilder: (_) => [
                if (_flags.isNotEmpty) _menuItem(Texts.send, _send),
                _menuItem(Texts.openFiles, _openFiles),
                _menuItem(Texts.events, _openEvents),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _listFailed
            // No buttons here: there may be a list that we can't see.
            ? const _Explanation(Texts.listNotRead)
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

  PopupMenuItem<void> _menuItem(String text, VoidCallback onTap) =>
      PopupMenuItem(
        onTap: onTap,
        height: 64,
        child: Text(text, style: const TextStyle(fontSize: 20)),
      );

  Widget _withoutMap() => _Explanation(
    _opening
        ? Texts.opening
        : _mapFailed
        ? Texts.mapNotRead
        : _flags.isEmpty
        ? Texts.start
        : Texts.noMapYet,
  );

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
    final openText = hasMap
        ? Texts.openList
        : hasList
        ? Texts.openMap
        : Texts.openFiles;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        spacing: 8,
        children: [
          if (hasMap) _BigButton(Texts.findMe, _findMe),
          if (!hasMap || !hasList)
            _BigButton(openText, _opening ? null : _openFiles),
          if (hasList) _BigButton(Texts.list, _openList),
        ],
      ),
    );
  }
}

class _Explanation extends StatelessWidget {
  const _Explanation(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, style: const TextStyle(fontSize: 22)),
    ),
  );
}

class _BigButton extends StatelessWidget {
  const _BigButton(this.text, this.onPressed);

  final String text;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Expanded(
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(72),
        textStyle: const TextStyle(fontSize: 24),
      ),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}
