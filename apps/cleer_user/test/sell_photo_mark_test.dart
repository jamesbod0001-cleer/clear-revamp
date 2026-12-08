import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cleer/domain/utils/photo_mark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _gradient(int w, int h, {bool flip = false}) {
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final fx = (flip ? w - 1 - x : x) / w, fy = y / h;
      // A bumpy picture, the same at any size: brightness rises and falls across it.
      final v = (127 + 100 * math.sin(fx * 9) * math.cos(fy * 5)).round();
      im.setPixelRgb(x, y, v, (v * 2) % 256, 255 - v);
    }
  }
  return img.encodePng(im);
}

void main() {
  test('a mark is 16 hex characters, one bit per neighbour pair', () {
    final dark = [for (var y = 0; y < 8; y++) [for (var x = 0; x < 9; x++) 200 - x * 10]];
    expect(photoMarkFromGrey(dark), 'ffffffffffffffff');
    final light = [for (var y = 0; y < 8; y++) [for (var x = 0; x < 9; x++) x * 10]];
    expect(photoMarkFromGrey(light), '0000000000000000');
  });

  test('the same picture saved again keeps its mark; resized it stays close; a different one does not', () {
    final big = photoMark(_gradient(360, 320))!;
    final again = photoMark(Uint8List.fromList(_gradient(360, 320)))!;
    final small = photoMark(_gradient(180, 160))!;
    final other = photoMark(_gradient(360, 320, flip: true))!;
    expect(big, hasLength(16));
    expect(again, big);
    expect(photoMarkDistance(small, big), lessThanOrEqualTo(4));
    expect(photoMarkDistance(other, big), greaterThan(6));
  });

  test('bytes that are not a picture have no mark', () {
    expect(photoMark(Uint8List.fromList([1, 2, 3, 4])), isNull);
  });
}
