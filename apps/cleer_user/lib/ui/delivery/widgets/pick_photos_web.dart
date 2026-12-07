import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:web/web.dart' as web;

/// Picks photos in a browser by reading the chosen files directly.
///
/// The photo picker plugin hands back a temporary link to each picture, and on iPhone browsers that link is often
/// dead by the time the app reads it after returning from the camera ("Could not load Blob from its URL"). Reading
/// the browser's own file object has no link to lose. The identity selfie uses the same approach (pick_selfie_web.dart).
/// Each photo is scaled down to 1600 px and saved as JPEG so uploads stay small on mobile data.
/// Returns null if the person backs out.
Future<List<XFile>?> pickPhotosInBrowser({required bool camera, required int max}) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/*'
    ..multiple = !camera && max > 1
    ..style.display = 'none';
  if (camera) input.capture = 'environment';
  final picked = Completer<List<web.File>>();
  input.addEventListener(
    'change',
    ((web.Event _) {
      final files = input.files;
      if (!picked.isCompleted) picked.complete([for (var i = 0; i < (files?.length ?? 0) && i < max; i++) files!.item(i)!]);
    }).toJS,
  );
  input.addEventListener('cancel', ((web.Event _) { if (!picked.isCompleted) picked.complete(const []); }).toJS);
  web.document.body!.appendChild(input);
  final List<web.File> files;
  try {
    input.click();
    files = await picked.future.timeout(const Duration(minutes: 5), onTimeout: () => const []);
  } finally {
    input.remove();
  }
  if (files.isEmpty) return null;
  final out = <XFile>[];
  for (final file in files) {
    if (file.size < 1 || file.size > 40 * 1024 * 1024) throw const FormatException('That photo is too large. Choose a smaller one.');
    final bytes = await _jpeg(file) ?? (await file.arrayBuffer().toDart).toDart.asUint8List();
    out.add(XFile.fromData(bytes, name: 'photo_${DateTime.now().microsecondsSinceEpoch}.jpg', mimeType: 'image/jpeg', length: bytes.length));
  }
  return out;
}

/// The picture scaled to at most 1600 px as JPEG, or null if this browser cannot decode it (the original is used then).
Future<Uint8List?> _jpeg(web.File file) async {
  try {
    final bitmap = await web.window.createImageBitmap(file).toDart;
    try {
      if (bitmap.width < 1 || bitmap.height < 1) return null;
      final scale = math.min(1.0, 1600 / math.max(bitmap.width, bitmap.height));
      final canvas = web.HTMLCanvasElement()
        ..width = math.max(1, (bitmap.width * scale).round())
        ..height = math.max(1, (bitmap.height * scale).round());
      (canvas.getContext('2d') as web.CanvasRenderingContext2D).drawImage(bitmap, 0, 0, canvas.width, canvas.height);
      final encoded = Completer<web.Blob?>();
      canvas.toBlob(((web.Blob? value) => encoded.complete(value)).toJS, 'image/jpeg', 0.8.toJS);
      final blob = await encoded.future.timeout(const Duration(seconds: 15));
      return blob == null ? null : (await blob.arrayBuffer().toDart).toDart.asUint8List();
    } finally {
      bitmap.close();
    }
  } catch (_) {
    return null;
  }
}

/// A video filmed now (or chosen), read straight from the browser's file. Null if the person backs out.
Future<XFile?> pickVideoInBrowser({required int maxBytes}) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'video/*'
    ..style.display = 'none';
  input.capture = 'environment';
  final picked = Completer<web.File?>();
  input.addEventListener('change', ((web.Event _) { if (!picked.isCompleted) picked.complete(input.files?.item(0)); }).toJS);
  input.addEventListener('cancel', ((web.Event _) { if (!picked.isCompleted) picked.complete(null); }).toJS);
  web.document.body!.appendChild(input);
  final web.File? file;
  try {
    input.click();
    file = await picked.future.timeout(const Duration(minutes: 10), onTimeout: () => null);
  } finally {
    input.remove();
  }
  if (file == null) return null;
  if (file.size < 1 || file.size > maxBytes) throw const FormatException('That video is too large. Record a shorter one.');
  final bytes = (await file.arrayBuffer().toDart).toDart.asUint8List();
  final type = file.type.isNotEmpty ? file.type : 'video/mp4';
  final ext = type.contains('quicktime') ? 'mov' : type.contains('webm') ? 'webm' : 'mp4';
  return XFile.fromData(bytes, name: 'video_${DateTime.now().microsecondsSinceEpoch}.$ext', mimeType: type, length: bytes.length);
}
