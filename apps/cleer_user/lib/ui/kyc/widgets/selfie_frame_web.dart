import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// The current frame of the live camera as a JPEG, read straight from the page's video element.
/// The camera plugin's own takePicture hands back a blob link that has to be fetched again, and that fetch fails in
/// some browsers ("Could not load Blob from its URL"); drawing the frame needs no link. Null when there is no video.
Future<Uint8List?> grabCameraFrame() async {
  final video = web.document.querySelector('video') as web.HTMLVideoElement?;
  if (video == null || video.videoWidth == 0 || video.videoHeight == 0) return null;
  final canvas = web.HTMLCanvasElement()
    ..width = video.videoWidth
    ..height = video.videoHeight;
  (canvas.getContext('2d') as web.CanvasRenderingContext2D).drawImage(video, 0, 0);
  final encoded = Completer<web.Blob?>();
  canvas.toBlob(((web.Blob? blob) => encoded.complete(blob)).toJS, 'image/jpeg', 0.9.toJS);
  final blob = await encoded.future.timeout(const Duration(seconds: 10));
  if (blob == null) return null;
  return (await blob.arrayBuffer().toDart).toDart.asUint8List();
}
