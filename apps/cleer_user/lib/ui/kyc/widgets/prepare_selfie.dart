import 'dart:typed_data';

import 'package:image/image.dart' as image;

const maxSelfieBytes = 5 * 1024 * 1024;

Uint8List prepareSelfie(Uint8List source) {
  if (source.isEmpty || source.length > maxSelfieBytes) {
    throw const FormatException('Unsupported selfie size');
  }
  final image.Decoder decoder;
  if (source.length >= 3 &&
      source[0] == 255 &&
      source[1] == 216 &&
      source[2] == 255) {
    decoder = image.JpegDecoder();
  } else if (source.length >= 8 &&
      source[0] == 137 &&
      source[1] == 80 &&
      source[2] == 78 &&
      source[3] == 71) {
    decoder = image.PngDecoder();
  } else {
    throw const FormatException('Unsupported selfie format');
  }
  final image.Image? decoded;
  try {
    final info = decoder.startDecode(source);
    if (info == null ||
        info.width <= 0 ||
        info.height <= 0 ||
        info.width * info.height > 16000000) {
      throw const FormatException('Unsupported selfie dimensions');
    }
    decoded = decoder.decodeFrame(0);
  } catch (_) {
    throw const FormatException('Unreadable selfie');
  }
  if (decoded == null) throw const FormatException('Unreadable selfie');
  final oriented = image.bakeOrientation(decoded);
  final resized = oriented.width > 1080 || oriented.height > 1080
      ? image.copyResize(
          oriented,
          width: oriented.width >= oriented.height ? 1080 : null,
          height: oriented.height > oriented.width ? 1080 : null,
        )
      : oriented;
  final jpeg = image.encodeJpg(resized, quality: 85);
  if (jpeg.length > maxSelfieBytes) {
    throw const FormatException('Unsupported selfie size');
  }
  return jpeg;
}
