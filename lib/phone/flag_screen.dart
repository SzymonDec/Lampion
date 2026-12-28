import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'buttons.dart';
import 'camera.dart';
import 'code_formatter.dart';
import 'dialogs.dart';
import '../core/event_map.dart';
import 'gps.dart';
import 'my_position.dart';
import '../core/spot.dart';
import 'spot_store.dart';
import '../core/texts.dart';

/// A position is good enough when it is this exact, in metres.
const goodAccuracy = 15.0;

/// How long we look for a better position after "Hung". Later, the user has
/// probably walked away.
const improveTime = Duration(seconds: 15);

/// How long "measure again" waits for the first position. GPS that was just
/// turned on needs more time.
const firstFixTime = Duration(minutes: 1);

/// One flag: type its code and tap "Hung", or correct it later.
///
/// Closes with true if the user wants to move the flag on the map.
class FlagScreen extends StatefulWidget {
  const FlagScreen({
    super.key,
    required this.flag,
    required this.store,
    required this.gps,
    required this.camera,
    required this.canMove,
  });

  final Spot flag;
  final SpotStore store;
  final Gps gps;
  final Camera camera;

  /// False if there is no map to move the flag on.
  final bool canMove;

  @override
  State<FlagScreen> createState() => _FlagScreenState();
}

class _FlagScreenState extends State<FlagScreen> {
  /// The flag as it is saved in the database.
  late Spot _flag = widget.flag;
  Uint8List? _photo;

  final _code = TextEditingController();

  /// True when the user is correcting the code of a flag that hangs.
  bool _correcting = false;

  /// True while a code is being saved, so a second tap does nothing.
  bool _savingCode = false;

  bool _takingPhoto = false;

  /// The newest save. The next one waits for it, so none is skipped.
  Future<void> _lastSave = Future.value();

  /// GPS measures from the moment this screen opens.
  late final _me = MyPosition(widget.gps);

  /// True while each better position is saved. It ends when the position is
  /// good, when the time is over, or when the user touches the screen or
  /// leaves. So the position never follows a user who walks away.
  bool _improving = false;
  Timer? _improveTimeOver;

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _me
      ..addListener(_onPosition)
      ..start(ask: true);
    _lifecycle = AppLifecycleListener(
      onPause: () {
        _improving = false;
        _me.stop();
      },
      // The user may come back from the settings, where they turned GPS on.
      onResume: () => _me.start(ask: _me.problem == GpsProblem.off),
    );
    _loadPhoto();
    _loadDraft();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _improveTimeOver?.cancel();
    _me.dispose();
    _code.dispose();
    super.dispose();
  }

  // ---------- Position ----------

  void _onPosition() {
    if (!mounted) return;
    setState(() {});
    final best = _me.best;
    if (_improving && best != null) _savePosition(best);
  }

  /// Saves [fix] if it is better than what we have.
  Future<void> _savePosition(Fix fix) => _save(
    // The user may touch the screen while an earlier save is still running.
    () => widget.store.update(
      _flag.id,
      (s) => _improving ? s.withBetterPosition(fix) : s,
    ),
  );

  void _improveFor(Duration time) {
    _improveTimeOver?.cancel();
    _improveTimeOver = Timer(time, () {
      if (mounted) setState(() => _improving = false);
    });
    setState(() => _improving = true);
  }

  void _measureAgain() {
    _improveFor(firstFixTime);
    _onPosition();
  }

  /// Stops when the position is good.
  void _checkImproving() {
    if (_flag.hungLat != null && !_needsBetterPosition) _improving = false;
  }

  bool get _needsBetterPosition =>
      _flag.hungLat == null || (_flag.accuracy ?? 0) > goodAccuracy;

  // ---------- Saving ----------

  /// Runs [action] after the saves before it, and then shows the flag that it
  /// saved. False if it could not be saved.
  Future<bool> _save(Future<Spot> Function() action) {
    final result = _lastSave.then((_) => _saveNow(action));
    _lastSave = result;
    return result;
  }

  Future<bool> _saveNow(Future<Spot> Function() action) async {
    try {
      final saved = await action();
      if (!mounted) return true;
      setState(() {
        final hadPosition = _flag.hungLat != null;
        _flag = saved;
        // "Measure again" waited for the first position. Now improve it.
        if (_improving && !hadPosition && _flag.hungLat != null) {
          _improveFor(improveTime);
        }
        _checkImproving();
      });
      return true;
    } catch (e) {
      _improving = false;
      _showNotSaved(e);
      return false;
    }
  }

  void _showNotSaved(Object error) {
    if (mounted) showMessage(context, Texts.flagNotSaved, '$error');
  }

  /// The "Hung" button, and "Save code" when correcting.
  Future<void> _saveCode() async {
    if (_savingCode) return;
    setState(() => _savingCode = true);
    try {
      await _checkAndSaveCode();
    } catch (e) {
      _showNotSaved(e);
    } finally {
      if (mounted) setState(() => _savingCode = false);
    }
  }

  Future<void> _checkAndSaveCode() async {
    final code = cleanCode(_code.text);
    if (code.isEmpty) {
      await showMessage(context, Texts.noCode, Texts.noCodeText);
      return;
    }
    if (!await _codeIsAllowed(code) || !mounted) return;

    if (_correcting) {
      final saved = await _save(
        () => widget.store.update(
          _flag.id,
          (s) => s.withCode(code),
          removeDraft: _flag.id,
        ),
      );
      if (saved && mounted) setState(() => _correcting = false);
      return;
    }

    final at = DateTime.now();
    final fix = _me.best;
    final saved = await _save(
      () => widget.store.update(
        _flag.id,
        (s) => s.hang(code: code, at: at, fix: fix),
        removeDraft: _flag.id,
      ),
    );
    if (saved && mounted && _needsBetterPosition) _improveFor(improveTime);
  }

  /// Warns about a repeated code. The user may still use it.
  Future<bool> _codeIsAllowed(String code) async {
    final spots = await widget.store.load();
    final other = spotWithCode(spots, code, exceptId: _flag.id);
    if (other == null) return true;
    if (!mounted) return false;
    return askUser(
      context,
      title: Texts.repeatedCode,
      text: Texts.alreadyOn(code, other),
      yes: Texts.useAnyway,
      no: Texts.change,
    );
  }

  /// The code of the flag that hangs, or null if it doesn't hang yet.
  String? get _hungCode => _flag.status == Status.planned ? null : _flag.code;

  /// The code that was typed the last time, if it was never saved. A draft
  /// that corrects another code than the flag has now is too old.
  Future<void> _loadDraft() async {
    try {
      final draft = await widget.store.loadDraft(_flag.id);
      final code = draft?['code'];
      if (code is! String || draft?['corrects'] != _hungCode) return;
      if (!mounted || _code.text.isNotEmpty) return;
      _code.text = code;
      if (_hungCode != null) setState(() => _correcting = true);
    } catch (e) {
      debugPrint('Could not read the draft: $e');
    }
  }

  /// Keeps the code while the user is typing it, in case the app closes.
  Future<void> _saveDraft(String code) async {
    if (_savingCode) return;
    try {
      await widget.store.saveDraft(
        _flag.id,
        code.isEmpty || code == _hungCode
            ? null
            : {'code': code, 'corrects': ?_hungCode},
      );
    } catch (e) {
      // "Hung" will tell the user if the database really doesn't work.
      debugPrint('Could not keep the draft: $e');
    }
  }

  void _stopCorrecting() {
    _saveDraft('');
    setState(() => _correcting = false);
  }

  Future<void> _backToPlan() async {
    final sure = await askUser(
      context,
      title: Texts.backToPlanTitle,
      text: Texts.backToPlanText(_flag.label, _metresFromPlan),
      yes: Texts.yesBack,
      no: Texts.keep,
    );
    if (!sure || !mounted) return;
    await _save(() => widget.store.update(_flag.id, (s) => s.movedTo(null)));
  }

  double get _metresFromPlan =>
      metresBetween(_flag.lat, _flag.lon, _flag.place.lat, _flag.place.lon);

  Future<void> _notHung() async {
    final sure = await askUser(
      context,
      title: Texts.notHungTitle,
      text: Texts.notHungText(_flag.label),
      yes: Texts.yesNotHung,
      no: Texts.keep,
    );
    if (!sure || !mounted) return;
    final saved = await _save(
      () =>
          widget.store.update(_flag.id, (s) => s.notHung(), removePhoto: true),
    );
    if (!saved || !mounted) return;
    _code.clear();
    setState(() => _photo = null);
  }

  // ---------- Photo ----------

  Future<void> _loadPhoto() async {
    try {
      final photo = await widget.store.loadPhoto(_flag.id);
      if (mounted) setState(() => _photo = photo);
    } catch (e) {
      debugPrint('Could not read the photo: $e');
    }
  }

  Future<void> _takePhoto() async {
    if (_takingPhoto) return;
    _takingPhoto = true;
    try {
      await widget.store.startPhoto(_flag.id);
      final photo = await widget.camera.takePhoto();
      if (photo == null) {
        await widget.store.cancelPhoto();
        return;
      }
      await widget.store.savePhoto(_flag.id, photo);
      if (mounted) setState(() => _photo = photo);
    } catch (e) {
      if (mounted) {
        await showMessage(context, Texts.thisPhotoNotSaved, Texts.tryAgain(e));
      }
    } finally {
      _takingPhoto = false;
    }
  }

  // ---------- What is on the screen ----------

  @override
  Widget build(BuildContext context) {
    final typing = _flag.status == Status.planned || _correcting;
    return Listener(
      // Any touch ends the measuring at once. The screen changes only when the
      // finger is up again, or a button could move away from under it.
      onPointerDown: (_) => _improving = false,
      onPointerUp: (_) => _onPosition(),
      onPointerCancel: (_) => _onPosition(),
      child: Scaffold(
        appBar: AppBar(
          // A hung flag shows its code below, in large letters.
          title: Text(
            typing ? _flag.label : '',
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),
          actions: [
            // Up here it can be seen when the keyboard is open too.
            if (widget.canMove)
              TextButton.icon(
                onPressed: () => Navigator.pop(context, true),
                icon: const Icon(Icons.open_with, size: 28),
                label: const Text(Texts.move, style: TextStyle(fontSize: 22)),
              ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_flag.note.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(_flag.note, style: const TextStyle(fontSize: 20)),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  _statusText(),
                  style: const TextStyle(fontSize: 20),
                ),
              ),
              ...typing ? _typingParts() : _hungParts(),
              if (_flag.movedLat != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SmallButton(
                    text: Texts.backToPlan,
                    onPressed: _backToPlan,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// For example "Not hung yet, 120 m from you".
  String _statusText() {
    final fix = _me.fix;
    final (:lat, :lon) = _flag.place;
    return [
      switch (_flag.status) {
        Status.planned => Texts.planned,
        Status.hung => Texts.isHung,
        Status.collected => Texts.collected,
        Status.other => _flag.statusText, // such a flag has no page yet
      },
      if (fix != null) Texts.away(metresBetween(fix.lat, fix.lon, lat, lon)),
      if (_flag.movedLat != null) Texts.fromPlan(_metresFromPlan),
    ].join(', ');
  }

  List<Widget> _typingParts() => [
    TextField(
      controller: _code,
      autofocus: true,
      autocorrect: false,
      enableSuggestions: false,
      textCapitalization: TextCapitalization.characters,
      inputFormatters: [CodeFormatter()],
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold),
      decoration: const InputDecoration(
        labelText: Texts.code,
        border: OutlineInputBorder(),
      ),
      onChanged: _saveDraft,
      onSubmitted: (_) => _saveCode(),
    ),
    const SizedBox(height: 16),
    BigButton(
      text: _correcting ? Texts.saveCode : Texts.hang,
      onPressed: _savingCode ? null : _saveCode,
    ),
    const SizedBox(height: 16),
    if (_correcting)
      _smallButton(text: Texts.cancel, onPressed: _stopCorrecting)
    else
      ..._gpsParts(),
  ];

  List<Widget> _hungParts() {
    // Times with an offset are read as UTC, so turn them back.
    final time = DateTime.tryParse(_flag.hungAt)?.toLocal();
    final accuracy = _flag.accuracy;
    final photo = _photo;
    return [
      Row(
        children: [
          const Icon(Icons.check_circle, size: 48, color: Colors.green),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _flag.code,
              style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        [
          Texts.saved,
          if (time != null) Texts.hungAt(clockTime(time)),
          if (_flag.hungLat != null && accuracy != null)
            Texts.position(accuracy.round()),
        ].join(', '),
        style: const TextStyle(fontSize: 20),
      ),
      if (_flag.hungLat == null)
        Text(
          Texts.noPosition,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.error,
          ),
        ),
      if (_needsBetterPosition) ...[
        const SizedBox(height: 16),
        if (_improving && _me.problem == null)
          const Text(
            Texts.standStill,
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
        ..._gpsParts(),
        if (!_improving && _me.problem == null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _smallButton(
              text: Texts.measureAgain,
              onPressed: _measureAgain,
            ),
          ),
      ],
      const SizedBox(height: 24),
      BigButton(text: Texts.back, onPressed: () => Navigator.maybePop(context)),
      const SizedBox(height: 16),
      _smallButton(
        text: photo == null ? Texts.takePhoto : Texts.takeNewPhoto,
        onPressed: _takePhoto,
      ),
      if (photo != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Image.memory(photo, height: 240),
        ),
      _smallButton(
        text: Texts.correctCode,
        onPressed: () => setState(() {
          _code.text = _flag.code;
          _correcting = true;
        }),
      ),
      _smallButton(text: Texts.notHung, onPressed: _notHung),
    ];
  }

  Widget _smallButton({
    required String text,
    required VoidCallback onPressed,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: SmallButton(text: text, onPressed: onPressed),
  );

  /// What GPS is doing now, and a button if the user must do something.
  List<Widget> _gpsParts() {
    final problem = _me.problem;
    final fix = _me.fix;
    final text = switch (problem) {
      GpsProblem.off => '${Texts.gpsOff} ${Texts.noPositionSaved}',
      GpsProblem.notAllowed =>
        '${Texts.gpsNotAllowed} ${Texts.noPositionSaved}',
      GpsProblem.notExact => '${Texts.gpsNotExact} ${Texts.noPositionSaved}',
      null when fix == null => Texts.gpsSearching,
      null => Texts.gps(fix!.accuracy.round()),
    };
    return [
      Text(text, style: const TextStyle(fontSize: 20)),
      if (problem != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _smallButton(
            text: Texts.openSettings,
            onPressed: () => widget.gps.openSettings(problem),
          ),
        ),
    ];
  }
}
