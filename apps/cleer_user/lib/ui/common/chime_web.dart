import 'package:web/web.dart' as web;

/// Browsers: a soft tone made on the spot (higher to start, lower to end), so no sound file is downloaded.
void playChime({bool end = false}) {
  final ctx = web.AudioContext();
  final tone = ctx.createOscillator(), gain = ctx.createGain();
  final now = ctx.currentTime;
  tone.type = 'sine';
  tone.frequency.value = end ? 587 : 880;
  gain.gain.setValueAtTime(.07, now);
  gain.gain.exponentialRampToValueAtTime(.0001, now + .18);
  tone.connect(gain);
  gain.connect(ctx.destination);
  tone.start(now);
  tone.stop(now + .2);
}
