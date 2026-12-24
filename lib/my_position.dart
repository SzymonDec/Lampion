import 'dart:async';

import 'package:flutter/foundation.dart';

import 'gps.dart';
import 'spot.dart';

/// Where the user is now. Tells its listeners about every change.
class MyPosition extends ChangeNotifier {
  MyPosition(this._gps);

  final Gps _gps;

  /// The newest measurement. Null if there is none, or if it is too old.
  Fix? get fix => _fix;
  Fix? _fix;

  /// What stops GPS from working, or null.
  GpsProblem? get problem => _problem;
  GpsProblem? _problem;

  StreamSubscription<Fix>? _measuring;
  Timer? _tooOld;

  /// Goes up with each start and stop, so that an older start knows that it
  /// must not go on.
  int _turn = 0;

  /// Starts measuring. If [ask] is true, Android may ask for permission.
  Future<void> start({required bool ask}) async {
    stop();
    final turn = _turn;
    try {
      final problem = await _gps.check(ask: ask);
      if (turn != _turn) return;
      _problem = problem;
      notifyListeners();
      if (problem == null) {
        _measuring = _gps.watch().listen(_onFix, onError: _onError);
      }
    } on Exception catch (e) {
      if (turn == _turn) _onError(e);
    }
  }

  /// Stops measuring, which saves the battery.
  void stop() {
    _turn++;
    _tooOld?.cancel();
    unawaited(_measuring?.cancel());
    _measuring = null;
    _fix = null;
  }

  void _onFix(Fix fix) {
    // After 10 seconds without news, the user may be somewhere else.
    _tooOld?.cancel();
    _tooOld = Timer(const Duration(seconds: 10), () {
      _fix = null;
      notifyListeners();
    });
    _fix = fix;
    _problem = null;
    notifyListeners();
  }

  void _onError(Object error) {
    debugPrint('GPS: $error');
    _fix = null;
    _problem = GpsProblem.off;
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
