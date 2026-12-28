import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'buttons.dart';
import 'dialogs.dart';
import 'gps.dart';
import 'map_view.dart';
import 'my_position.dart';
import '../core/new_flag.dart';
import '../core/spot.dart';
import 'spot_store.dart';
import '../core/texts.dart';

/// The flag that was saved. [before] is what it was earlier, if it is a
/// planned flag that hangs now, or null if it is really a new one.
typedef SavedFlag = ({Spot flag, Spot? before});

/// Adds a flag that is not in the plan: put the cross right, type the code,
/// tap "Save". Closes with a [SavedFlag], or null if nothing was saved.
class NewFlagScreen extends StatefulWidget {
  const NewFlagScreen({
    super.key,
    required this.flags,
    required this.store,
    required this.map,
    required this.me,
    required this.start,
    this.draft,
  });

  /// The flags that are shown on the map.
  final List<Spot> flags;

  final SpotStore store;
  final SavedMap map;

  /// Belongs to the map screen, which starts and stops it.
  final MyPosition me;

  /// The part of the map that the user was looking at.
  final MapMiddle start;

  /// What was typed before the app closed, or null.
  final FlagDraft? draft;

  @override
  State<NewFlagScreen> createState() => _NewFlagScreenState();
}

class _NewFlagScreenState extends State<NewFlagScreen> {
  final _mapView = GlobalKey<MapViewState>();
  late final _code = TextEditingController(text: widget.draft?.code);
  late final _note = TextEditingController(text: widget.draft?.note);

  /// The older draft, if its cross had a place. The place, the time and the
  /// GPS measurement come from then, because the user may have walked on.
  late final _old = (widget.draft?.placed ?? false) ? widget.draft : null;

  /// True after the user moved the map. Then GPS doesn't move it any more.
  bool _byHand = false;

  /// Where the map starts, and later the place under the cross.
  late final MapMiddle _start;
  late Place _cross;

  bool _saving = false;

  /// True when this flag is saved or thrown away, so no draft is needed.
  bool _finished = false;

  /// True if there is a draft of this flag in the database.
  late bool _kept = widget.draft != null;

  /// Runs while the map moves, so that not every step of it is saved.
  Timer? _draftSoon;

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _cross = widget.draft?.cross ?? _gpsPlace ?? widget.start.place;
    _start = (place: _cross, zoom: widget.start.zoom);
    widget.me.addListener(_onGps);
    _lifecycle = AppLifecycleListener(onPause: _saveDraft);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _draftSoon?.cancel();
    widget.me.removeListener(_onGps);
    _code.dispose();
    _note.dispose();
    super.dispose();
  }

  // ---------- The cross ----------

  /// Where GPS wants the cross, or null if it must stay.
  Place? get _gpsPlace => gpsForCross(
    widget.me.best,
    widget.map.map,
    byHand: _byHand || _old != null,
  );

  /// False while the cross only stands somewhere by chance.
  bool get _placed => _byHand || _old != null || _gpsPlace != null;

  void _onGps() {
    final place = _gpsPlace;
    if (place != null) _mapView.currentState?.centre(place.lat, place.lon);
    setState(() {});
    _saveDraftSoon();
  }

  void _onMiddle(Place middle) {
    _cross = middle;
    _saveDraftSoon();
  }

  void _onMovedByHand() {
    if (!_byHand) setState(() => _byHand = true);
  }

  // ---------- The draft ----------

  bool get _hasText => _code.text.isNotEmpty || _note.text.isNotEmpty;

  void _saveDraftSoon() {
    if (_draftSoon?.isActive ?? false) return;
    _draftSoon = Timer(const Duration(milliseconds: 300), _saveDraft);
  }

  /// Keeps what is on the screen, in case the app closes.
  Future<void> _saveDraft() async {
    final worthKeeping = _hasText || _byHand;
    if (_finished || !(worthKeeping || _kept)) return;
    _kept = worthKeeping;
    final draft = FlagDraft(
      code: _code.text,
      note: _note.text,
      cross: _cross,
      placed: _placed,
      at: _old?.at ?? DateTime.now(),
      fix: _fix,
    );
    try {
      await widget.store.saveDraft(
        newFlagDraft,
        worthKeeping ? draft.toJson() : null,
      );
    } catch (e) {
      // "Save" will tell the user if the database really doesn't work.
      debugPrint('Could not keep the draft: $e');
    }
  }

  Future<void> _leave() async {
    if (_saving) return;
    if (_hasText) {
      final sure = await askUser(
        context,
        title: Texts.throwAwayTitle,
        text: Texts.throwAwayText,
        yes: Texts.throwAway,
        no: Texts.keepWriting,
      );
      if (!sure || !mounted) return;
    }
    _finished = true;
    try {
      await widget.store.saveDraft(newFlagDraft, null);
    } catch (e) {
      debugPrint('Could not remove the draft: $e');
    }
    if (mounted) Navigator.pop(context);
  }

  // ---------- Saving ----------

  /// What GPS measured at the flag, or null.
  Fix? get _fix => _old != null ? _old.fix : widget.me.best;

  Future<void> _save() async {
    if (_saving || !_placed) return;
    setState(() => _saving = true);
    try {
      final saved = await _askAndSave();
      if (saved != null && mounted) Navigator.pop(context, saved);
    } catch (e) {
      _finished = false;
      if (mounted) {
        await showMessage(context, Texts.flagNotSaved, Texts.tryAgain(e));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Null if the user must change something first.
  Future<SavedFlag?> _askAndSave() async {
    // Everything as it was when the user tapped "Save".
    final code = cleanCode(_code.text);
    final cross = _cross;
    final byHand = _byHand;
    final fix = _fix;
    final at = _old?.at ?? DateTime.now();

    if (code.isEmpty) {
      await showMessage(context, Texts.noCode, Texts.noCodeText);
      return null;
    }
    if (!widget.map.map.contains(cross.lat, cross.lon)) {
      await showMessage(context, Texts.flagNotSaved, Texts.crossOutside);
      return null;
    }
    final choice = await _ask(code, cross);
    if (choice == null) return null;

    _finished = true;
    final planned = choice.hang;
    if (planned == null) {
      final flag = await widget.store.addNewFlag(
        (name) => Spot(
          id: newId(),
          name: name,
          lat: cross.lat,
          lon: cross.lon,
          note: _note.text.trim(),
        ).hang(code: code, at: at, fix: fix),
      );
      return (flag: flag, before: null);
    }

    late Spot before;
    late Spot after;
    await widget.store.update(planned.id, (s) {
      before = s;
      after = s.hang(code: code, at: at, fix: fix).withMoreNote(_note.text);
      if (byHand) after = after.movedTo(cross);
      return after;
    }, removeDraft: newFlagDraft);
    return (flag: after, before: before);
  }

  /// Asks one question at most, and none if all is well.
  Future<FlagChoice?> _ask(String code, Place cross) async {
    final spots = await widget.store.load();
    if (!mounted) return null;
    final near = plannedNear(spots, cross);
    final other = spotWithCode(spots, code);
    final warning = other == null ? null : Texts.alreadyOn(code, other);

    if (near.isNotEmpty) {
      return askIfPlanned(context, near: near, warning: warning);
    }
    if (warning == null) return (hang: null);
    final anyway = await askUser(
      context,
      title: Texts.repeatedCode,
      text: '$warning ${Texts.saveAnywayQuestion}',
      yes: Texts.saveAnyway,
      no: Texts.change,
    );
    return anyway ? (hang: null) : null;
  }

  // ---------- What is on the screen ----------

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: Scaffold(
      appBar: AppBar(title: const Text(Texts.newFlag), toolbarHeight: 48),
      body: SafeArea(
        child: Column(
          children: [
            _aboutCross(),
            Expanded(
              child: ClipRect(
                child: ColoredBox(
                  color: Colors.white,
                  child: MapView(
                    key: _mapView,
                    saved: widget.map,
                    flags: widget.flags,
                    me: widget.me,
                    start: _start,
                    // Without a place, show the same part as before.
                    startClose: _placed || widget.draft != null,
                    cross: '',
                    onMiddle: _onMiddle,
                    onMovedByHand: _onMovedByHand,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                spacing: 8,
                children: [
                  // Side by side, so that more of the map can be seen above
                  // the keyboard.
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(flex: 4, child: _codeField()),
                      Expanded(flex: 5, child: _noteField()),
                    ],
                  ),
                  BigButton(
                    text: Texts.save,
                    onPressed: _saving || !_placed ? null : _save,
                    height: 64,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  /// One line above the map: who holds the cross, or what the user must do.
  Widget _aboutCross() {
    final old = _old;
    final best = widget.me.best;
    final text = _byHand
        ? Texts.crossByHand
        : old != null
        ? Texts.crossFromDraft(clockTime(old.at))
        : _placed
        ? Texts.crossFromGps(best!.accuracy.round())
        : switch (widget.me.problem) {
            GpsProblem.off => Texts.gpsOff,
            GpsProblem.notAllowed => Texts.gpsNotAllowed,
            GpsProblem.notExact => Texts.gpsNotExact,
            null when best != null && best.accuracy <= goodForCross =>
              Texts.outside,
            null => Texts.gpsNotGood,
          };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Text(
        _placed ? text : '$text ${Texts.putCross}',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 18,
          fontWeight: _placed ? null : FontWeight.bold,
          color: _placed ? null : Theme.of(context).colorScheme.error,
        ),
      ),
    );
  }

  Widget _codeField() => TextField(
    controller: _code,
    autofocus: true,
    autocorrect: false,
    enableSuggestions: false,
    textCapitalization: TextCapitalization.characters,
    inputFormatters: [
      FilteringTextInputFormatter.allow(RegExp(r'[\p{L}\p{N}]', unicode: true)),
      LengthLimitingTextInputFormatter(6),
    ],
    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
    decoration: const InputDecoration(
      labelText: Texts.shortCode,
      border: OutlineInputBorder(),
      isDense: true,
    ),
    onChanged: (_) => _saveDraft(),
    onSubmitted: (_) => _save(),
  );

  Widget _noteField() => TextField(
    controller: _note,
    textCapitalization: TextCapitalization.sentences,
    style: const TextStyle(fontSize: 26),
    decoration: const InputDecoration(
      labelText: Texts.note,
      border: OutlineInputBorder(),
      isDense: true,
    ),
    onChanged: (_) => _saveDraft(),
    onSubmitted: (_) => _save(),
  );
}
