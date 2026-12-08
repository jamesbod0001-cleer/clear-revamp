import 'package:flutter/services.dart';

/// Phones: the system's own short click, which follows the ringer switch.
void playChime({bool end = false}) {
  SystemSound.play(SystemSoundType.click);
}
