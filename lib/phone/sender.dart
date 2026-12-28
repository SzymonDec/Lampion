import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

/// Gives a list to another app or saves it as a file. Neither needs the
/// internet. Tests use a pretend one instead.
class Sender {
  const Sender();

  /// Opens the phone's share menu. False if the user chose nothing there.
  Future<bool> share(String name, Uint8List file) => _share(
    ShareParams(
      files: [XFile.fromData(file, mimeType: 'text/csv')],
      fileNameOverrides: [name],
    ),
  );

  /// The same for [files] of any kind that are on the phone already.
  Future<bool> shareFiles(List<File> files) => _share(
    ShareParams(
      files: [
        for (final file in files)
          XFile(file.path, mimeType: 'application/octet-stream'),
      ],
    ),
  );

  Future<bool> _share(ShareParams what) async {
    final result = await SharePlus.instance.share(what);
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
