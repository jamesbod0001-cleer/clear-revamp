import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'selfie_quality.dart';

/// The current frame of the live camera as a JPEG, read straight from the page's video element.
/// The camera plugin's own takePicture hands back a blob link that has to be fetched again, and that fetch fails in
/// some browsers ("Could not load Blob from its URL"); drawing the frame needs no link. [crop] (left, top, width,
/// height, 0–1 of the frame) keeps only that part: what the oval showed. Null when there is no video.
Future<Uint8List?> grabCameraFrame({(double, double, double, double)? crop}) async {
  final video = web.document.querySelector('video') as web.HTMLVideoElement?;
  if (video == null || video.videoWidth == 0 || video.videoHeight == 0) return null;
  final vw = video.videoWidth, vh = video.videoHeight;
  final (cx, cy, cw, ch) = crop ?? (0.0, 0.0, 1.0, 1.0);
  final sx = (cx * vw).round(), sy = (cy * vh).round();
  final sw = (cw * vw).round().clamp(1, vw - sx), sh = (ch * vh).round().clamp(1, vh - sy);
  final canvas = web.HTMLCanvasElement()
    ..width = sw
    ..height = sh;
  (canvas.getContext('2d') as web.CanvasRenderingContext2D).drawImage(video, sx, sy, sw, sh, 0, 0, sw, sh);
  final encoded = Completer<web.Blob?>();
  canvas.toBlob(((web.Blob? blob) => encoded.complete(blob)).toJS, 'image/jpeg', 0.92.toJS);
  final blob = await encoded.future.timeout(const Duration(seconds: 10));
  if (blob == null) return null;
  return (await blob.arrayBuffer().toDart).toDart.asUint8List();
}

Future<bool>? _loading;

/// Loads the live face finder (web/face) once. False when this browser cannot run it: the selfie step then works
/// as before, with the button only.
Future<bool> loadFaceGuide() => _loading ??= _load().catchError((Object e) {
  _loading = null; // a dropped connection can be tried again next time the camera opens
  return false;
});

Future<bool> _load() async {
  if (!web.window.has('cleerFace')) {
    final ready = Completer<void>();
    void onReady(web.Event _) {
      if (!ready.isCompleted) ready.complete();
    }

    final listener = onReady.toJS;
    web.window.addEventListener('cleer-face-ready', listener);
    final script = web.HTMLScriptElement()
      ..type = 'module'
      ..src = '/face/face_guide.mjs';
    script.onerror = ((web.Event _) {
      if (!ready.isCompleted) ready.completeError(StateError('face guide did not load'));
    }).toJS;
    web.document.head!.append(script);
    try {
      await ready.future.timeout(const Duration(seconds: 30));
    } finally {
      web.window.removeEventListener('cleer-face-ready', listener);
    }
  }
  final face = web.window['cleerFace'];
  final started = face.callMethod<JSPromise<JSBoolean>>('start'.toJS);
  return (await started.toDart.timeout(const Duration(seconds: 45))).toDart;
}

/// One look at the live camera. Null while the camera or the face finder is not ready.
FaceSighting? readFace() {
  if (!web.window.has('cleerFace')) return null;
  final JSObject? r;
  try {
    r = web.window['cleerFace'].callMethod<JSObject?>('read'.toJS);
  } catch (_) {
    return null;
  }
  if (r == null) return null;
  double n(String k, [double fallback = 0]) => (r![k] as JSNumber?)?.toDartDouble ?? fallback;
  (double, double)? point(String x, String y) => r!.has(x) && r.has(y) ? (n(x), n(y)) : null;
  return FaceSighting(
    count: n('count').round(),
    others: n('others').round(),
    frameWidth: n('vw'),
    frameHeight: n('vh'),
    x: n('x'),
    y: n('y'),
    w: n('w'),
    h: n('h'),
    rightEye: point('rex', 'rey'),
    leftEye: point('lex', 'ley'),
    nose: point('nx', 'ny'),
    faceLight: n('faceLight', 128),
    frameLight: n('frameLight', 128),
  );
}

/// The live camera's frame size in pixels, or null before it shows.
(double, double)? cameraFrameSize() {
  final video = web.document.querySelector('video') as web.HTMLVideoElement?;
  if (video == null || video.videoWidth == 0 || video.videoHeight == 0) return null;
  return (video.videoWidth.toDouble(), video.videoHeight.toDouble());
}
