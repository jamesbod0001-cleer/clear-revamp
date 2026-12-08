import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Ava's voice: says short lines out loud with the device's own speech, and remembers when it has been switched off.
/// Speech is a nicety on top of the words on screen, so nothing here ever throws or blocks a flow for long.
class VoiceReply {
  VoiceReply({FlutterTts? tts, FlutterSecureStorage? storage})
      : _tts = tts ?? FlutterTts(),
        _storage = storage ?? const FlutterSecureStorage();

  /// No speaker and nothing saved: tests, and anywhere speech is not wanted.
  VoiceReply.silent()
      : _tts = null,
        _storage = null;

  final FlutterTts? _tts;
  final FlutterSecureStorage? _storage;
  static const _mutedKey = 'ava_voice_off', _metKey = 'ava_met';

  final muted = ValueNotifier<bool>(false);
  final speaking = ValueNotifier<bool>(false);
  bool _ready = false;
  bool _loaded = false;

  /// Reads the saved choice. Safe to call many times.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      muted.value = await _storage?.read(key: _mutedKey) == '1';
    } catch (_) {/* Voice stays on. */}
  }

  Future<void> setMuted(bool off) async {
    muted.value = off;
    if (off) await stop();
    try {
      await _storage?.write(key: _mutedKey, value: off ? '1' : '0');
    } catch (_) {/* Remembered for this visit only. */}
  }

  /// True the first time only, so Ava says who she is once.
  Future<bool> firstMeeting() async {
    final storage = _storage;
    if (storage == null) return false;
    try {
      if (await storage.read(key: _metKey) != null) return false;
      await storage.write(key: _metKey, value: '1');
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _setUp() async {
    final tts = _tts;
    if (_ready || tts == null) return;
    _ready = true;
    await tts.awaitSpeakCompletion(true);
    // A Nigerian English voice where the device has one, else its usual English voice.
    for (final lang in const ['en-NG', 'en-GB', 'en-US']) {
      try {
        if (await tts.isLanguageAvailable(lang) == true) {
          await tts.setLanguage(lang);
          break;
        }
      } catch (_) {/* Try the next. */}
    }
    await tts.setSpeechRate(kIsWeb ? 1.0 : .5);
  }

  /// Call from the tap that opens the mic: browsers only let a page speak later if it first spoke during a tap.
  Future<void> prime() async {
    final tts = _tts;
    if (tts == null || muted.value) return;
    try {
      await _setUp();
      if (!kIsWeb) return;
      await tts.setVolume(0);
      unawaited(tts.speak(' '));
      await tts.setVolume(1);
    } catch (_) {/* No voice here. */}
  }

  /// Says [text]. Finishes when it has been said, at once when the voice is off, and after a few seconds at most.
  Future<void> speak(String text) async {
    final tts = _tts;
    if (tts == null || muted.value || text.trim().isEmpty) return;
    try {
      await _setUp();
      speaking.value = true;
      await Future.any<void>([tts.speak(text).then((_) {}), Future<void>.delayed(Duration(milliseconds: 2500 + text.length * 70))]);
    } catch (_) {/* The words are on screen. */} finally {
      speaking.value = false;
    }
  }

  Future<void> stop() async {
    speaking.value = false;
    try {
      await _tts?.stop();
    } catch (_) {/* Nothing was playing. */}
  }
}

final voiceReplyProvider = Provider<VoiceReply>((ref) => VoiceReply());
