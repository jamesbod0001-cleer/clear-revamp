import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cleer/ui/kyc/widgets/selfie_quality.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;

/// A portrait photo: a lit oval "face" with eyes and a mouth in the middle, a wall around it, and sensor noise.
Uint8List photo({int width = 720, int height = 960, int face = 170, int wall = 150, int noise = 6, int seed = 1, bool grey = false}) {
  final r = math.Random(seed);
  final img = image.Image(width: width, height: height);
  final cx = width / 2, cy = height * 0.45, rx = width * 0.28, ry = height * 0.3;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final dx = (x - cx) / rx, dy = (y - cy) / ry;
      final inFace = dx * dx + dy * dy <= 1;
      final eye = ((x - (cx - rx * 0.4)).abs() < rx * 0.12 || (x - (cx + rx * 0.4)).abs() < rx * 0.12) &&
          (y - (cy - ry * 0.2)).abs() < ry * 0.05;
      final mouth = (x - cx).abs() < rx * 0.35 && (y - (cy + ry * 0.45)).abs() < ry * 0.03;
      var v = inFace ? (eye || mouth ? face - 110 : face) : wall + ((x ~/ 40) % 2) * 12;
      v = (v + r.nextInt(noise * 2 + 1) - noise).clamp(0, 255);
      img.setPixelRgb(x, y, v, grey ? v : (v * 0.85).round(), grey ? v : (v * 0.75).round());
    }
  }
  return image.encodeJpg(img, quality: 85);
}

void main() {
  test('an ordinary, well-lit selfie passes', () {
    expect(selfieQualityIssue(photo()), isNull);
  });

  test('a dim but usable indoor selfie passes', () {
    expect(selfieQualityIssue(photo(face: 95, wall: 80)), isNull);
  });

  test('a photo in the dark is refused as too dark', () {
    expect(selfieQualityIssue(photo(face: 30, wall: 25, noise: 4)), SelfieIssue.tooDark);
  });

  test('a washed-out photo is refused as too bright', () {
    expect(selfieQualityIssue(photo(face: 250, wall: 250, noise: 2, grey: true)), SelfieIssue.tooBright);
  });

  test('a bright window behind a shadowed face is refused as backlit', () {
    expect(selfieQualityIssue(photo(face: 70, wall: 235, noise: 4)), SelfieIssue.backlit);
  });

  test('a heavily blurred selfie is refused as blurry', () {
    final sharp = image.decodeJpg(photo())!;
    final blurred = image.encodeJpg(image.gaussianBlur(sharp, radius: 14), quality: 85);
    expect(selfieQualityIssue(blurred), SelfieIssue.blurry);
  });

  test('a blank, flat photo is refused as blurry', () {
    final flat = image.Image(width: 720, height: 960)..clear(image.ColorRgb8(140, 120, 110));
    expect(selfieQualityIssue(image.encodeJpg(flat)), SelfieIssue.blurry);
  });

  test('a tiny photo is refused as too small', () {
    expect(selfieQualityIssue(photo(width: 200, height: 220)), SelfieIssue.tooSmall);
  });

  test('a landscape photo is checked the same way', () {
    expect(selfieQualityIssue(photo(width: 960, height: 720)), isNull);
  });

  test('the live hint reads the brightness of the middle of a frame', () {
    final plane = Uint8List(64 * 48)..fillRange(0, 64 * 48, 30);
    expect(frameBrightness(plane, 64, 48, 64), 30);
    expect(frameBrightness(Uint8List(0), 64, 48, 64), 128);
  });
}
