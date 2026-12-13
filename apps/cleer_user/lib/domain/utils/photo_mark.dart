import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// A photo's mark: a 64-bit difference hash, as 16 hex characters. The same picture saved again, resized or
/// recompressed keeps its mark, so a seller who reuses another seller's product photos is caught
/// (amplify/functions/shared/pay-code-actions.ts setPayCodePhotos). Null when the bytes aren't a picture.
String? photoMark(Uint8List bytes) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;
  final small = img.grayscale(img.copyResize(decoded, width: 9, height: 8, interpolation: img.Interpolation.average));
  return photoMarkFromGrey([
    for (var y = 0; y < 8; y++) [for (var x = 0; x < 9; x++) small.getPixel(x, y).r.toInt()],
  ]);
}

/// The mark from an 8-row, 9-column grid of grey levels: one bit per pair of neighbours, set when the left is brighter.
String photoMarkFromGrey(List<List<int>> grey) {
  var bits = BigInt.zero;
  for (var y = 0; y < 8; y++) {
    for (var x = 0; x < 8; x++) {
      bits = (bits << 1) | (grey[y][x] > grey[y][x + 1] ? BigInt.one : BigInt.zero);
    }
  }
  return bits.toRadixString(16).padLeft(16, '0');
}

/// How many of the 64 bits differ between two marks. A resized copy is usually within a few bits; the server
/// matches marks exactly today, so near copies need a near-match search there (noted as needs backend).
int photoMarkDistance(String a, String b) {
  var x = BigInt.parse(a, radix: 16) ^ BigInt.parse(b, radix: 16);
  var n = 0;
  while (x > BigInt.zero) {
    n += (x & BigInt.one).toInt();
    x = x >> 1;
  }
  return n;
}
