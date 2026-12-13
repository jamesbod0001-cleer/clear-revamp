import 'dart:typed_data';

import 'selfie_quality.dart';

/// Phones take the photo through the camera plugin; only the web reads the frame itself (selfie_frame_web.dart).
Future<Uint8List?> grabCameraFrame({(double, double, double, double)? crop}) async => null;

/// The live face finder runs on the web only (selfie_frame_web.dart); phones keep the light hint.
Future<bool> loadFaceGuide() async => false;

FaceSighting? readFace() => null;

(double, double)? cameraFrameSize() => null;
