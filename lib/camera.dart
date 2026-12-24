import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

/// The phone's camera. Tests use a pretend one instead.
class Camera {
  const Camera();

  /// Opens the camera. Gives null if the user goes back without a photo.
  Future<Uint8List?> takePhoto() async {
    // Small enough for the database, large enough to recognise the place.
    final photo = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 75,
    );
    return photo == null ? null : _read(photo);
  }

  /// A photo that was taken while Android had closed Lampion, or null.
  Future<Uint8List?> lostPhoto() async {
    if (!Platform.isAndroid) return null;
    final lost = await ImagePicker().retrieveLostData();
    final photo = lost.file;
    return photo == null ? null : _read(photo);
  }

  Future<Uint8List> _read(XFile photo) => photo.readAsBytes();
}
