import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'camera.dart';
import 'dialogs.dart';
import 'event_map.dart';
import 'gps.dart';
import 'spot.dart';
import 'spot_store.dart';
import 'texts.dart';

/// A position is good enough when it is this exact, in metres. Until then we
/// keep measuring, and the user should stay by the flag.
const goodAccuracy = 15.0;

/// How long we look for a better position once we have one. Later, the user
/// has probably walked away from the flag.
const improveTime = Duration(minutes: 1);

/// One flag: type its code and tap "Hung", or correct it later.
class FlagScreen extends StatefulWidget {
  const FlagScreen({
    super.key,
    required this.flag,
    required this.store,
    required this.gps,
    required this.camera,
  });

  final Spot flag;
  final SpotStore store;
  final Gps gps;
  final Camera camera;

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

  /// The newest save. The next one waits for it, so none is skipped.
  Future<void> _lastSave = Future.value();

  /// Where we are now. Null if the last measurement is too old.
  Fix? _fix;
  Timer? _fixTooOld;
  GpsProblem? _gpsProblem;
  StreamSubscription<Fix>? _gps;
  bool _gpsStarting = false;

  /// True from "Hung" until the position is good, or the user leaves.
  bool _measuring = false;
  Timer? _improveTimeOver;

  /// True while the camera or the settings are open. The user is then still
  /// at the flag. Otherwise, leaving the app ends the measuring.
  bool _backSoon = false;

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // The user may come back from the settings, where they turned GPS on.
    _lifecycle = AppLifecycleListener(
      onPause: () {
        if (!_backSoon) _measuring = false;
      },
      onResume: () {
        _backSoon = false;
        _startGps(ask: _gpsProblem == GpsProblem.off);
      },
    );
    _startGps(ask: true);
    _loadPhoto();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _gps?.cancel();
    _fixTooOld?.cancel();
    _improveTimeOver?.cancel();
    _code.dispose();
    super.dispose();
  }

  // ---------- GPS ----------

  Future<void> _startGps({required bool ask}) async {
    if (_gpsStarting) return;
    _gpsStarting = true;
    try {
      unawaited(_gps?.cancel());
      _gps = null;
      final problem = await widget.gps.check(ask: ask);
      if (!mounted) return;
      setState(() {
        _gpsProblem = problem;
        _fix = null;
      });
      if (problem == null) {
        _gps = widget.gps.watch().listen(_onFix, onError: _onGpsError);
      }
    } on Exception catch (e) {
      _onGpsError(e);
    } finally {
      _gpsStarting = false;
    }
  }

  Future<void> _openSettings(GpsProblem problem) async {
    _backSoon = true;
    await widget.gps.openSettings(problem);
  }

  void _onGpsError(Object error) {
    debugPrint('GPS: $error');
    if (!mounted) return;
    setState(() {
      _fix = null;
      _gpsProblem = GpsProblem.off;
    });
  }

  void _onFix(Fix fix) {
    if (!mounted) return;
    // After 10 seconds without news, we may have walked away from there.
    _fixTooOld?.cancel();
    _fixTooOld = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _fix = null);
    });
    setState(() => _fix = fix);
    if (_measuring) _savePosition(fix);
  }

  /// Saves [fix] if it is better than what we have.
  Future<void> _savePosition(Fix fix) => _save(
    () => widget.store.update(_flag.id, (s) => s.withBetterPosition(fix)),
  );

  void _startMeasuring() {
    _improveTimeOver?.cancel();
    _improveTimeOver = null;
    setState(() => _measuring = true);
  }

  /// Stops when the position is good, or a minute after the first position.
  void _checkMeasuring() {
    if (!_measuring || _flag.hungLat == null) return;
    if ((_flag.accuracy ?? 0) <= goodAccuracy) {
      _measuring = false;
    } else {
      _improveTimeOver ??= Timer(improveTime, () {
        if (mounted) setState(() => _measuring = false);
      });
    }
  }

  // ---------- Saving ----------

  /// Runs [action] after the saves before it, and then shows what is really
  /// in the database. False if it could not be saved.
  Future<bool> _save(Future<void> Function() action) {
    final result = _lastSave.then((_) => _saveNow(action));
    _lastSave = result;
    return result;
  }

  Future<bool> _saveNow(Future<void> Function() action) async {
    try {
      await action();
      final spots = await widget.store.load();
      if (!mounted) return true;
      setState(() {
        _flag = spots.firstWhere((s) => s.id == _flag.id);
        _checkMeasuring();
      });
      return true;
    } catch (e) {
      _measuring = false;
      _showNotSaved(e);
      return false;
    }
  }

  void _showNotSaved(Object error) {
    if (mounted) showMessage(context, 'NOT saved', '$error');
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
      await showMessage(context, 'No code', 'Type the letters on the flag.');
      return;
    }
    if (!await _codeIsAllowed(code) || !mounted) return;

    if (_correcting) {
      final saved = await _save(
        () => widget.store.update(_flag.id, (s) => s.withCode(code)),
      );
      if (saved && mounted) setState(() => _correcting = false);
      return;
    }

    final at = DateTime.now();
    final fix = _fix;
    _startMeasuring();
    await _save(
      () => widget.store.update(
        _flag.id,
        (s) => s.hang(code: code, at: at, fix: fix),
      ),
    );
  }

  /// Warns about a repeated code. The user may still use it.
  Future<bool> _codeIsAllowed(String code) async {
    final spots = await widget.store.load();
    final other = spotWithCode(spots, code, exceptId: _flag.id);
    if (other == null) return true;
    if (!mounted) return false;
    return askUser(
      context,
      title: 'Repeated code',
      text: '${other.name} already has the code $code.',
      yes: 'Use it anyway',
      no: 'Change it',
    );
  }

  Future<void> _notHung() async {
    final sure = await askUser(
      context,
      title: 'Not hung?',
      text:
          '${_flag.name} goes back to planned. Its code, time, position and '
          'photo are deleted.',
      yes: 'Delete them',
      no: 'Keep',
    );
    if (!sure || !mounted) return;
    _measuring = false;
    final saved = await _save(
      () =>
          widget.store.update(_flag.id, (s) => s.notHung(), deletePhoto: true),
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
    if (_backSoon) return;
    _backSoon = true;
    try {
      await widget.store.startPhoto(_flag.id);
      final photo = await widget.camera.takePhoto();
      if (photo == null) {
        await widget.store.cancelPhoto();
        return;
      }
      await widget.store.savePhoto(_flag.id, photo);
      await _loadPhoto();
    } catch (e) {
      if (mounted) await showMessage(context, 'The photo is NOT saved', '$e');
    } finally {
      _backSoon = false;
    }
  }

  // ---------- What is on the screen ----------

  @override
  Widget build(BuildContext context) {
    final typing = _flag.status == Status.planned || _correcting;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _flag.name,
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
        ),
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
              child: Text(_statusText(), style: const TextStyle(fontSize: 20)),
            ),
            ...typing ? _typingParts() : _hungParts(),
          ],
        ),
      ),
    );
  }

  /// For example "Not hung yet, 120 m from you".
  String _statusText() {
    final fix = _fix;
    final (:lat, :lon) = _flag.place;
    return [
      switch (_flag.status) {
        Status.planned => Texts.planned,
        Status.hung => Texts.isHung,
        Status.collected => Texts.collected,
      },
      if (fix != null) Texts.away(metresBetween(fix.lat, fix.lon, lat, lon)),
    ].join(', ');
  }

  List<Widget> _typingParts() => [
    TextField(
      controller: _code,
      autofocus: true,
      autocorrect: false,
      enableSuggestions: false,
      textCapitalization: TextCapitalization.characters,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold),
      decoration: const InputDecoration(
        labelText: 'Code on the flag',
        border: OutlineInputBorder(),
      ),
      onSubmitted: (_) => _saveCode(),
    ),
    const SizedBox(height: 16),
    _BigButton(
      text: _correcting ? 'Save code' : 'Hung',
      onPressed: _savingCode ? null : _saveCode,
    ),
    const SizedBox(height: 16),
    if (_correcting)
      _SmallButton(
        text: 'Cancel',
        onPressed: () => setState(() => _correcting = false),
      )
    else
      ..._gpsParts(),
  ];

  List<Widget> _hungParts() {
    final time = DateTime.tryParse(_flag.hungAt);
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
          'Saved',
          if (time != null) 'hung at ${_two(time.hour)}:${_two(time.minute)}',
          if (_flag.hungLat == null)
            'no position'
          else if (accuracy != null)
            'position ±${accuracy.round()} m',
        ].join(', '),
        style: const TextStyle(fontSize: 20),
      ),
      if (_measuring) ...[
        const SizedBox(height: 16),
        if (_gpsProblem == null)
          const Text(
            'Measuring the position. Stay by the flag, or go back if '
            'you don\'t want to wait.',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ..._gpsParts(),
      ],
      const SizedBox(height: 24),
      _BigButton(
        text: Texts.back,
        onPressed: () => Navigator.maybePop(context),
      ),
      const SizedBox(height: 16),
      _SmallButton(
        text: photo == null ? 'Take photo' : 'Take a new photo',
        onPressed: _takePhoto,
      ),
      if (photo != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Image.memory(photo, height: 240),
        ),
      if (!_measuring &&
          (_flag.hungLat == null || (accuracy ?? 0) > goodAccuracy))
        _SmallButton(
          text: 'I am at the flag: measure',
          onPressed: _startMeasuring,
        ),
      _SmallButton(
        text: 'Correct the code',
        onPressed: () => setState(() {
          _code.text = _flag.code;
          _measuring = false;
          _correcting = true;
        }),
      ),
      _SmallButton(text: 'Not hung', onPressed: _notHung),
    ];
  }

  /// What GPS is doing now, and a button if the user must do something.
  List<Widget> _gpsParts() {
    final problem = _gpsProblem;
    final fix = _fix;
    final text = switch (problem) {
      GpsProblem.off =>
        'GPS is off. Until you turn it on, no position is saved.',
      GpsProblem.notAllowed =>
        'Lampion may not use GPS. Until you allow it, no position is saved.',
      GpsProblem.notExact =>
        'Turn on "precise location" for Lampion. Until then, no position is '
            'saved.',
      null when fix == null => 'GPS: searching...',
      null => 'GPS: ±${fix!.accuracy.round()} m',
    };
    return [
      Text(text, style: const TextStyle(fontSize: 20)),
      if (problem != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _SmallButton(
            text: 'Open settings',
            onPressed: () => _openSettings(problem),
          ),
        ),
    ];
  }
}

String _two(int number) => number.toString().padLeft(2, '0');

class _BigButton extends StatelessWidget {
  const _BigButton({required this.text, required this.onPressed});

  final String text;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(88),
      textStyle: const TextStyle(fontSize: 28),
    ),
    child: Text(text),
  );
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({required this.text, required this.onPressed});

  final String text;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(60),
        textStyle: const TextStyle(fontSize: 20),
      ),
      child: Text(text),
    ),
  );
}
