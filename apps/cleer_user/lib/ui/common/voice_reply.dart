import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Ava's own voice (a natural Nigerian English voice the server makes), played as audio. When the server has no voice
/// for a line, or it can't play, Ava uses the device's speech instead.
abstract class VoiceAudio {
  /// The line as base64 MP3, or null when the server has no voice for it.
  Future<String?> fetch(String text);

  /// Plays [mp3] and finishes when it ends, or after [maxWait]. False when it couldn't play.
  Future<bool> play(Uint8List mp3, Duration maxWait);
  Future<void> stop();
}

/// The real player: the server's `avaSay` for the audio, and audioplayers to play it.
class ServerVoiceAudio implements VoiceAudio {
  ServerVoiceAudio(this._fetch);
  final Future<String?> Function(String text) _fetch;
  AudioPlayer? _player;

  @override
  Future<String?> fetch(String text) => _fetch(text);

  @override
  Future<bool> play(Uint8List mp3, Duration maxWait) async {
    final player = _player ??= AudioPlayer();
    final ended = player.onPlayerComplete.first;
    await player.play(BytesSource(mp3, mimeType: 'audio/mpeg'));
    await Future.any<void>([ended, Future<void>.delayed(maxWait)]);
    return true;
  }

  @override
  Future<void> stop() async => _player?.stop();
}

/// Ava's voice: says short lines out loud, in her own voice from the server where it's set up and the device's speech
/// otherwise, and remembers when it has been switched off. Speech is a nicety on top of the words on screen, so nothing
/// here ever throws or blocks a flow for long.
class VoiceReply {
  VoiceReply({FlutterTts? tts, FlutterSecureStorage? storage, VoiceAudio? audio})
      : _tts = tts ?? FlutterTts(),
        _storage = storage ?? const FlutterSecureStorage(),
        _audio = audio;

  /// No speaker and nothing saved: tests, and anywhere speech is not wanted.
  VoiceReply.silent()
      : _tts = null,
        _storage = null,
        _audio = null;

  final FlutterTts? _tts;
  final FlutterSecureStorage? _storage;
  final VoiceAudio? _audio;

  /// How long Ava waits for her own voice before speaking with the device's.
  static const fetchWait = Duration(seconds: 3);

  /// Lines Ava says often ("Hi, I'm Ava") are fetched once per visit.
  static const _keep = 20;
  final _clips = <String, String>{};
  int _said = 0;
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

  static Duration _longest(String text) => Duration(milliseconds: 2500 + text.length * 70);

  void _keepClip(String text, String clip) {
    if (_clips.length >= _keep) _clips.remove(_clips.keys.first);
    _clips[text] = clip;
  }

  /// Says [text], in Ava's own voice when [audio] (base64 MP3 from the server) is given or the server has one, else with
  /// the device's speech. Finishes when it has been said, at once when the voice is off, and after a few seconds at most.
  Future<void> speak(String text, [String? audio]) async {
    final tts = _tts;
    if ((tts == null && _audio == null) || muted.value || text.trim().isEmpty) return;
    final turn = ++_said;
    speaking.value = true;
    try {
      if (await _playOwn(text, audio, turn) || turn != _said || tts == null) return;
      await _setUp();
      await Future.any<void>([tts.speak(text).then((_) {}), Future<void>.delayed(_longest(text))]);
    } catch (_) {/* The words are on screen. */} finally {
      if (turn == _said) speaking.value = false;
    }
  }

  /// True when Ava's own voice said the line (or she was stopped while fetching it).
  Future<bool> _playOwn(String text, String? given, int turn) async {
    final out = _audio;
    if (out == null) return false;
    try {
      var clip = given ?? _clips[text];
      clip ??= await out.fetch(text).timeout(fetchWait);
      if (turn != _said) return true;
      if (clip == null || clip.isEmpty) return false;
      _keepClip(text, clip);
      return await out.play(base64Decode(clip), _longest(text));
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    _said++;
    speaking.value = false;
    try {
      await _audio?.stop();
    } catch (_) {/* Nothing was playing. */}
    try {
      await _tts?.stop();
    } catch (_) {/* Nothing was playing. */}
  }
}

final voiceReplyProvider = Provider<VoiceReply>((ref) {
  // Ava's own voice comes from the server (`avaSay`); signed out, the public lookup serves the same voice.
  Future<String?> fetch(String text) async {
    final repo = ref.read(growthRepositoryProvider);
    final signedIn = ref.read(authUseCaseProvider).value?.currentUserAuthIdentity != null;
    final r = signedIn ? await runGrowth(repo, 'avaSay', {'text': text}) : await runPublic(repo, 'avaSay', {'text': text});
    return r is Map ? r['voice'] as String? : null;
  }

  return VoiceReply(audio: ServerVoiceAudio(fetch));
});
