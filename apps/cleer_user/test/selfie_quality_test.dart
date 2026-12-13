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

  group('live face advice (web)', () {
    // A 1280×720 webcam: the oval shows the middle 0.473 of the width.
    const aspect = 212 / 252;
    FaceSighting face({double size = 0.6, double cx = 0.5, double cy = 0.45, int count = 1, int others = 0,
        double light = 150, double frame = 140, double turn = 0, double nod = 0.6}) {
      final (wx, wy, ww, wh) = ovalWindow(1280, 720, aspect);
      final w = size * ww, h = w * 1280 / 720 * 1.1;
      final x = wx + cx * ww - w / 2, y = wy + cy * wh - h / 2;
      final eyeY = y + h * 0.35, eyeGap = w * 0.4;
      final midX = x + w / 2;
      return FaceSighting(count: count, others: others, frameWidth: 1280, frameHeight: 720, x: x, y: y, w: w, h: h,
          rightEye: (midX - eyeGap / 2, eyeY), leftEye: (midX + eyeGap / 2, eyeY),
          nose: (midX + turn * eyeGap, eyeY + nod * eyeGap * 1280 / 720), faceLight: light, frameLight: frame);
    }

    test('the oval shows the middle of a wide webcam picture', () {
      final (x, y, w, h) = ovalWindow(1280, 720, aspect);
      expect(y, 0);
      expect(h, 1);
      expect(w, closeTo(0.473, 0.005));
      expect(x, closeTo((1 - w) / 2, 1e-9));
      // A tall phone picture is cut at top and bottom instead.
      final (_, ty, tw, th) = ovalWindow(720, 1280, aspect);
      expect(tw, 1);
      expect(th, lessThan(1));
      expect(ty, greaterThan(0));
    });

    test('a face filling the middle of the oval, looking straight, in good light is ready', () {
      expect(faceAdvice(face(), ovalAspect: aspect), FaceAdvice.good);
    });

    test('says what to change', () {
      expect(faceAdvice(const FaceSighting(count: 0, frameWidth: 1280, frameHeight: 720), ovalAspect: aspect), FaceAdvice.noFace);
      expect(faceAdvice(const FaceSighting(count: 0, frameWidth: 1280, frameHeight: 720, frameLight: 20), ovalAspect: aspect), FaceAdvice.tooDark);
      expect(faceAdvice(face(others: 1, count: 2), ovalAspect: aspect), FaceAdvice.moreThanOne);
      expect(faceAdvice(face(size: 0.3), ovalAspect: aspect), FaceAdvice.tooFar);
      expect(faceAdvice(face(size: 0.95), ovalAspect: aspect), FaceAdvice.tooClose);
      expect(faceAdvice(face(cx: 0.25), ovalAspect: aspect), FaceAdvice.offCentre);
      expect(faceAdvice(face(cy: 0.8), ovalAspect: aspect), FaceAdvice.offCentre);
      expect(faceAdvice(face(light: 40), ovalAspect: aspect), FaceAdvice.tooDark);
      expect(faceAdvice(face(light: 235), ovalAspect: aspect), FaceAdvice.tooBright);
      expect(faceAdvice(face(light: 80, frame: 170), ovalAspect: aspect), FaceAdvice.backlit);
      expect(faceAdvice(face(turn: 0.5), ovalAspect: aspect), FaceAdvice.lookStraight);
      expect(faceAdvice(face(nod: 1.6), ovalAspect: aspect), FaceAdvice.lookStraight);
    });
  });
}
