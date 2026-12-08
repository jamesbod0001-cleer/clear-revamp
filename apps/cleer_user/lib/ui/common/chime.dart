import 'package:flutter/services.dart';

import 'chime_io.dart' if (dart.library.js_interop) 'chime_web.dart' as impl;

/// The short sound and tap that say "I'm listening" (start) or "got it" (end). Never throws: a phone on silent, or a
/// browser that won't play sound yet, just stays quiet.
Future<void> listeningCue({bool end = false}) async {
  try {
    await HapticFeedback.lightImpact();
  } catch (_) {/* No vibration on this device. */}
  try {
    impl.playChime(end: end);
  } catch (_) {/* No sound. */}
}
