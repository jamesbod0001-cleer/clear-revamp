// Live face finder for the selfie step on the web. Loaded only when the selfie camera opens.
// Uses MediaPipe's face detector (Apache-2.0, files in this folder, served by Cleer itself) on the camera's
// <video> element and reports where the face is and how lit it is. The Dart side turns that into advice.
import { FaceDetector, FilesetResolver } from '/face/vision_bundle.mjs';

let detector = null;
let lastTime = -1;
const shade = document.createElement('canvas');
shade.width = 64;
shade.height = 48;
const pen = shade.getContext('2d', { willReadFrequently: true });

async function start() {
  if (detector) return true;
  const files = await FilesetResolver.forVisionTasks('/face');
  detector = await FaceDetector.createFromOptions(files, {
    baseOptions: { modelAssetPath: '/face/blaze_face_short_range.tflite', delegate: 'CPU' },
    runningMode: 'VIDEO',
    minDetectionConfidence: 0.6,
  });
  return true;
}

/** Average brightness (0-255) inside a box of the frame given in 0-1 units, and of the whole frame. */
function light(video, box) {
  pen.drawImage(video, 0, 0, shade.width, shade.height);
  const px = pen.getImageData(0, 0, shade.width, shade.height).data;
  let all = 0, allN = 0, face = 0, faceN = 0;
  const x0 = box ? Math.floor(box.x * shade.width) : -1, x1 = box ? Math.ceil((box.x + box.w) * shade.width) : -1;
  const y0 = box ? Math.floor(box.y * shade.height) : -1, y1 = box ? Math.ceil((box.y + box.h) * shade.height) : -1;
  for (let y = 0; y < shade.height; y++) {
    for (let x = 0; x < shade.width; x++) {
      const i = (y * shade.width + x) * 4;
      const v = 0.299 * px[i] + 0.587 * px[i + 1] + 0.114 * px[i + 2];
      all += v; allN++;
      if (x >= x0 && x < x1 && y >= y0 && y < y1) { face += v; faceN++; }
    }
  }
  return { face: faceN ? face / faceN : all / allN, frame: all / allN };
}

/** One look at the live camera. Null when the camera is not showing yet. All positions are 0-1 of the raw frame. */
function read() {
  const video = document.querySelector('video');
  if (!detector || !video || !video.videoWidth || !video.videoHeight || video.readyState < 2) return null;
  let now = performance.now();
  if (now <= lastTime) now = lastTime + 1;
  lastTime = now;
  const found = detector.detectForVideo(video, now).detections || [];
  const vw = video.videoWidth, vh = video.videoHeight;
  const out = { count: found.length, vw, vh };
  if (found.length) {
    // The biggest face is the person; any other is someone behind them.
    const best = found.reduce((a, b) => (b.boundingBox.width * b.boundingBox.height > a.boundingBox.width * a.boundingBox.height ? b : a));
    const b = best.boundingBox;
    out.x = b.originX / vw; out.y = b.originY / vh; out.w = b.width / vw; out.h = b.height / vh;
    const k = best.keypoints || [];
    if (k.length >= 3) {
      out.rex = k[0].x; out.rey = k[0].y; out.lex = k[1].x; out.ley = k[1].y; out.nx = k[2].x; out.ny = k[2].y;
    }
    // A second face only counts when it is a real face, not a poster far behind.
    out.others = found.filter((f) => f !== best && f.boundingBox.width > b.width * 0.45).length;
    const l = light(video, { x: out.x, y: out.y, w: out.w, h: out.h });
    out.faceLight = l.face; out.frameLight = l.frame;
  } else {
    const l = light(video, null);
    out.faceLight = l.face; out.frameLight = l.frame;
  }
  return out;
}

window.cleerFace = { start, read };
window.dispatchEvent(new Event('cleer-face-ready'));
