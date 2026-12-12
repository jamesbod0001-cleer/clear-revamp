import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as image;

/// What is wrong with a selfie before it is sent for the paid ID check. Null when the photo looks usable.
enum SelfieIssue { tooSmall, tooDark, tooBright, backlit, blurry }

/// Below this the face in the oval is too dark for the ID check to see.
const darkBelow = 45.0;

/// Above this, or with this share of blown-out pixels, the face is washed out.
const brightAbove = 222.0;
const blownShare = 0.35;

/// Light behind the person: the edges are this much brighter than a face that is itself dim.
const backlitGap = 70.0, backlitFaceBelow = 95.0;

/// Sharpness (variance of the Laplacian on a 320 px grey copy). Ordinary phone selfies score well above 100; only a
/// heavily blurred or blank photo falls under this.
const blurryBelow = 15.0;

/// Checks the light and sharpness of a selfie, looking mostly at the middle where the oval puts the face.
/// Pure Dart, so it gives the same answer on the phone and on the web. Thresholds are set loose on purpose: a
/// wrong refusal costs the person a retake, while a passed photo still goes through the provider's own checks.
SelfieIssue? selfieQualityIssue(Uint8List bytes) {
  final image.Image? decoded;
  try {
    decoded = image.decodeImage(bytes);
  } catch (_) {
    return null; // prepareSelfie has already refused anything unreadable
  }
  if (decoded == null) return null;
  final photo = image.bakeOrientation(decoded);
  if (math.min(photo.width, photo.height) < 240) return SelfieIssue.tooSmall;
  final small = image.copyResize(
    photo,
    width: photo.width >= photo.height ? 320 : null,
    height: photo.height > photo.width ? 320 : null,
  );
  final w = small.width, h = small.height;
  final lum = Float64List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      lum[y * w + x] = small.getPixel(x, y).luminanceNormalized * 255;
    }
  }
  // The middle, where the face is when it fills the oval, and the edges, which are background.
  final x0 = (w * 0.2).round(), x1 = (w * 0.8).round();
  final y0 = (h * 0.15).round(), y1 = (h * 0.85).round();
  final fx0 = (w * 0.3).round(), fx1 = (w * 0.7).round();
  final fy0 = (h * 0.25).round(), fy1 = (h * 0.65).round();
  var centre = 0.0, centreN = 0, edge = 0.0, edgeN = 0, blown = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final v = lum[y * w + x];
      if (x >= fx0 && x < fx1 && y >= fy0 && y < fy1) {
        centre += v;
        centreN++;
        if (v >= 250) blown++;
      } else if (x < x0 || x >= x1 || y < y0 || y >= y1) {
        edge += v;
        edgeN++;
      }
    }
  }
  final centreMean = centre / math.max(1, centreN);
  final edgeMean = edge / math.max(1, edgeN);
  if (centreMean < darkBelow) return SelfieIssue.tooDark;
  if (centreMean > brightAbove || blown / math.max(1, centreN) > blownShare) return SelfieIssue.tooBright;
  if (edgeMean - centreMean > backlitGap && centreMean < backlitFaceBelow) return SelfieIssue.backlit;

  var sum = 0.0, sumSq = 0.0, n = 0;
  for (var y = math.max(1, y0); y < math.min(h - 1, y1); y++) {
    for (var x = math.max(1, x0); x < math.min(w - 1, x1); x++) {
      final i = y * w + x;
      final l = 4 * lum[i] - lum[i - 1] - lum[i + 1] - lum[i - w] - lum[i + w];
      sum += l;
      sumSq += l * l;
      n++;
    }
  }
  if (n == 0) return null;
  final mean = sum / n;
  final variance = sumSq / n - mean * mean;
  if (variance < blurryBelow) return SelfieIssue.blurry;
  return null;
}

/// The average brightness (0–255) of the middle of a camera frame's brightness plane, for the live hint.
/// [plane] is the Y plane of a YUV frame: one byte of brightness per pixel, [rowStride] bytes a row.
double frameBrightness(Uint8List plane, int width, int height, int rowStride) {
  var sum = 0, n = 0;
  final x0 = width ~/ 4, x1 = width * 3 ~/ 4, y0 = height ~/ 4, y1 = height * 3 ~/ 4;
  for (var y = y0; y < y1; y += 8) {
    final row = y * rowStride;
    for (var x = x0; x < x1; x += 8) {
      final i = row + x;
      if (i >= plane.length) break;
      sum += plane[i];
      n++;
    }
  }
  return n == 0 ? 128 : sum / n;
}
