import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

/// Gives a list to another app or saves it as a file. Neither needs the
/// internet. Tests use a pretend one instead.
class Sender {
  const Sender();

  /// Opens the phone's share menu. False if the user chose nothing there.
  Future<bool> share(String name, Uint8List file) async {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(file, mimeType: 'text/csv')],
        fileNameOverrides: [name],
      ),
    );
    return result.status == ShareResultStatus.success;
  }

  /// Lets the user choose a folder. False if they go back.
  Future<bool> save(String name, Uint8List file) async =>
      await FilePicker.saveFile(
        fileName: name,
        bytes: file,
        mimeType: 'text/csv',
      ) !=
      null;
}

/// A name without the characters that Windows or Android refuse.
String cleanFileName(String name) => name
    .trim()
    .replaceAll(RegExp(r'\.csv$', caseSensitive: false), '')
    .replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '-');

/// The last part of a file name, such as kuba in jakuza-kuba. The phone
/// remembers it for the next time.
String senderIn(String name, String event) => name.startsWith('$event-')
    ? name.substring(event.length + 1)
    : name.substring(name.lastIndexOf('-') + 1);
