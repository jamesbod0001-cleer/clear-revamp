import 'dart:typed_data';

/// Phones take the photo through the camera plugin; only the web reads the frame itself (selfie_frame_web.dart).
Future<Uint8List?> grabCameraFrame() async => null;
