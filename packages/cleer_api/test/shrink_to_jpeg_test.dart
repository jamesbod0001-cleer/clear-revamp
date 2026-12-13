// On the web, pictures are shrunk in Dart before upload (the compression plugin's browser side needs a script the app
// does not load). This checks the shrinking: it fits the box, never enlarges, and never blocks an upload.
import 'dart:typed_data';

import 'package:cleer_api/src/services/media/media_service_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  Uint8List png(int w, int h) => Uint8List.fromList(img.encodePng(img.Image(width: w, height: h)));

  test('a large picture is fitted inside the box, keeping its shape, and saved as a JPEG', () async {
    final out = await shrinkToJpeg((bytes: png(400, 200), width: 100, height: 100, quality: 80));
    final decoded = img.decodeJpg(out)!;
    expect([decoded.width, decoded.height], [100, 50]);
  });

  test('a small picture is not enlarged', () async {
    final out = await shrinkToJpeg((bytes: png(40, 30), width: 1080, height: 1080, quality: 80));
    final decoded = img.decodeJpg(out)!;
    expect([decoded.width, decoded.height], [40, 30]);
  });

  test('bytes that are not a readable picture go through unchanged, so the upload still happens', () async {
    final odd = Uint8List.fromList([1, 2, 3, 4, 5]);
    expect(await shrinkToJpeg((bytes: odd, width: 100, height: 100, quality: 80)), odd);
  });
}
