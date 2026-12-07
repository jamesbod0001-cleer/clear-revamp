import 'package:image_picker/image_picker.dart';

/// Phone apps use the photo picker plugin; this browser-only picker is never called there.
Future<List<XFile>?> pickPhotosInBrowser({required bool camera, required int max}) async => null;
Future<XFile?> pickVideoInBrowser({required int maxBytes}) async => null;
