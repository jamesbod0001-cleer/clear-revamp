import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'prepare_selfie.dart';

Future<Uint8List?> pickSelfie({required bool upload}) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/*'
    ..style.display = 'none';
  if (!upload) input.capture = 'user';
  final picked = Completer<web.File?>();
  input.addEventListener(
    'change',
    ((web.Event _) {
      if (!picked.isCompleted) picked.complete(input.files?.item(0));
    }).toJS,
  );
  input.addEventListener(
    'cancel',
    ((web.Event _) {
      if (!picked.isCompleted) picked.complete(null);
    }).toJS,
  );
  web.document.body!.appendChild(input);
  final web.File? file;
  try {
    input.click();
    file = await picked.future.timeout(const Duration(minutes: 3));
  } finally {
    input.remove();
  }
  if (file == null) return null;
  if (file.size < 1 || file.size > 25 * 1024 * 1024) {
    throw const FormatException('Unsupported selfie size');
  }

  // Read the browser File directly. The image-picker plugin first resizes via
  // a blob URL, which can fail when iPhone Safari returns from its camera.
  if (file.size <= maxSelfieBytes) {
    final bytes = (await file.arrayBuffer().toDart).toDart.asUint8List();
    try {
      return prepareSelfie(bytes);
    } on FormatException {
      // Try the browser decoder for formats such as an iPhone HEIC photo.
    }
  }
  final bitmap = await web.window.createImageBitmap(file).toDart;
  try {
    if (bitmap.width < 1 ||
        bitmap.height < 1 ||
        bitmap.width * bitmap.height > 48000000) {
      throw const FormatException('Unsupported selfie dimensions');
    }
    final scale = math.min(1.0, 1080 / math.max(bitmap.width, bitmap.height));
    final canvas = web.HTMLCanvasElement()
      ..width = math.max(1, (bitmap.width * scale).round())
      ..height = math.max(1, (bitmap.height * scale).round());
    final context = canvas.getContext('2d') as web.CanvasRenderingContext2D;
    context.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    final encoded = Completer<web.Blob?>();
    canvas.toBlob(
      ((web.Blob? value) => encoded.complete(value)).toJS,
      'image/jpeg',
      0.85.toJS,
    );
    final jpeg = await encoded.future.timeout(const Duration(seconds: 10));
    if (jpeg == null) throw const FormatException('Could not prepare selfie');
    return prepareSelfie(
      (await jpeg.arrayBuffer().toDart).toDart.asUint8List(),
    );
  } finally {
    bitmap.close();
  }
}
