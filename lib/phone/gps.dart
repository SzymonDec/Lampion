import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../core/spot.dart';

/// Why the phone can't give us a position.
enum GpsProblem { off, notAllowed, notExact }

/// The phone's GPS. Tests use a pretend one instead.
class Gps {
  const Gps();

  /// What stops us from using GPS, or null if it is ready.
  ///
  /// If [ask] is true, Android may ask the user for permission.
  Future<GpsProblem?> check({required bool ask}) async {
    if (!await Geolocator.isLocationServiceEnabled()) return GpsProblem.off;

    var permission = await Geolocator.checkPermission();
    if (ask && permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      return GpsProblem.notAllowed;
    }
    // Android lets people allow only a rough position, wrong by kilometres.
    final exactness = await Geolocator.getLocationAccuracy();
    return exactness == LocationAccuracyStatus.reduced
        ? GpsProblem.notExact
        : null;
  }

  /// A new measurement about every second, for as long as someone listens.
  Stream<Fix> watch() {
    final settings = defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.best,
            intervalDuration: const Duration(seconds: 1),
            // Use the phone itself, not Google's service, which may want
            // the internet.
            forceLocationManager: true,
          )
        : const LocationSettings(accuracy: LocationAccuracy.best);
    return Geolocator.getPositionStream(
      locationSettings: settings,
    ).map((p) => Fix(lat: p.latitude, lon: p.longitude, accuracy: p.accuracy));
  }

  /// Opens the phone's settings, where the user can solve [problem].
  Future<void> openSettings(GpsProblem problem) async {
    if (problem == GpsProblem.off) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }
}
