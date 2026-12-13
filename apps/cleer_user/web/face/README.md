# Live face finder for the selfie step (web)

`face_guide.mjs` is Cleer's. The rest is third-party, unchanged, served by Cleer itself so the page's security
rules (script-src 'self') allow it and no customer data goes to another site:

- `vision_bundle.mjs`, `vision_wasm_*` from npm `@mediapipe/tasks-vision@0.10.21` (Apache-2.0, Google).
- `blaze_face_short_range.tflite` from
  `https://storage.googleapis.com/mediapipe-models/face_detector/blaze_face_short_range/float16/latest/`
  (Apache-2.0, Google). sha256 b4578f35940bf5a1a655214a1cce5cab13eba73c1297cd78e1a04c2380b0152f.

They load only when the selfie camera opens (about 2–3 MB over the wire). The browser picks the `nosimd` copy only
when it cannot run the faster one.
