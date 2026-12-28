import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps a second copy of a list in Documents/Lampion on the phone, where it
/// stays if the app is removed or doesn't open any more. The other half is
/// SafetyCopy.kt. Tests use a pretend one instead.
class SafetyCopy {
  const SafetyCopy();

  static const _channel = MethodChannel('lampion/files');

  /// Writes [contents] instead of the older copy with this [name].
  ///
  /// The real list is in the database already. So if this fails, for example
  /// because the phone is full, the user can go on working.
  Future<void> keep(String name, Uint8List contents) async {
    try {
      await _channel.invokeMethod<void>('keepCopy', {
        'name': name,
        'contents': contents,
      });
    } catch (e) {
      debugPrint('Could not write the copy: $e');
    }
  }
}
