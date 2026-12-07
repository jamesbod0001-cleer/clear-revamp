import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import 'prepare_selfie.dart';

Future<Uint8List?> pickSelfie({required bool upload}) async {
  final file = await ImagePicker().pickImage(
    source: upload ? ImageSource.gallery : ImageSource.camera,
    preferredCameraDevice: CameraDevice.front,
    maxWidth: 1080,
    imageQuality: 85,
  );
  if (file == null) return null;
  if (await file.length() > maxSelfieBytes) throw const FormatException();
  return prepareSelfie(await file.readAsBytes());
}
