import 'dart:async';

import 'package:flutter/foundation.dart';

import 'gps.dart';
import '../core/spot.dart';

/// After this time the user may be somewhere else, so we forget a measurement.
const tooOld = Duration(seconds: 10);

/// Where the user is now. Tells its listeners about every change.
class MyPosition extends ChangeNotifier {
  MyPosition(this._gps);

  final Gps _gps;

  /// The measurements of the last 10 seconds, the newest at the end. Each has
  /// a timer that removes it.
  final _recent = <(Fix, Timer)>[];

  /// The newest measurement. Null if there is none, or if it is too old.
  Fix? get fix => _recent.isEmpty ? null : _recent.last.$1;

  /// The most accurate measurement of the last 10 seconds.
  Fix? get best {
    Fix? best;
    for (final (fix, _) in _recent) {
      if (best == null || fix.accuracy <= best.accuracy) best = fix;
    }
    return best;
  }

  /// What stops GPS from working, or null.
  GpsProblem? get problem => _problem;
  GpsProblem? _problem;

  StreamSubscription<Fix>? _measuring;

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
    unawaited(_measuring?.cancel());
    _measuring = null;
    _forgetAll();
  }

  void _forgetAll() {
    for (final (_, timer) in _recent) {
      timer.cancel();
    }
    _recent.clear();
  }

  void _onFix(Fix fix) {
    final timer = Timer(tooOld, () {
      _recent.removeAt(0); // the oldest one is always the first
      notifyListeners();
    });
    _recent.add((fix, timer));
    _problem = null;
    notifyListeners();
  }

  void _onError(Object error) {
    debugPrint('GPS: $error');
    _forgetAll();
    _problem = GpsProblem.off;
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
