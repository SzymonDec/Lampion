import 'package:flutter/services.dart';

/// Files that the user taps or shares in another app, such as WhatsApp. The
/// other half is MainActivity.kt. Tests use a pretend one instead.
class Inbox {
  const Inbox();

  static const _channel = MethodChannel('lampion/files');

  /// The file that is waiting, only once. Null if there is none.
  Future<Uint8List?> take() async {
    try {
      return await _channel.invokeMethod<Uint8List>('take');
    } on MissingPluginException {
      return null; // Only Android has the other half.
    }
  }

  /// Calls [onArrived] when a file comes while the app is open.
  void listen(void Function()? onArrived) => _channel.setMethodCallHandler(
    onArrived == null ? null : (_) async => onArrived(),
  );
}
