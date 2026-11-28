import 'dart:typed_data';

import 'package:cleer/ui/kyc/widgets/prepare_selfie.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;

void main() {
  test('normalizes a large PNG into a resized JPEG for preview and upload', () {
    final source = image.encodePng(image.Image(width: 1200, height: 1600));
    final jpeg = prepareSelfie(source);
    expect(jpeg.take(2).toList(), [255, 216]);
    final decoded = image.decodeJpg(jpeg)!;
    expect(decoded.height, 1080);
    expect(decoded.width, 810);
  });

  test('rejects empty, corrupt, and oversized input', () {
    for (final input in [
      Uint8List(0),
      Uint8List.fromList([1, 2, 3]),
      Uint8List(maxSelfieBytes + 1),
    ]) {
      expect(() => prepareSelfie(input), throwsFormatException);
    }
  });
}
