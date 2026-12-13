import 'dart:async';
import 'dart:typed_data';

import 'package:cleer/ui/common/voice_reply.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// The device's own speech, recorded instead of spoken.
class _Tts extends FlutterTts {
  final said = <String>[];
  @override
  Future<dynamic> awaitSpeakCompletion(bool awaitCompletion) async => 1;
  @override
  Future<dynamic> isLanguageAvailable(String language) async => language == 'en-NG';
  @override
  Future<dynamic> setLanguage(String language) async => 1;
  @override
  Future<dynamic> setSpeechRate(double rate) async => 1;
  @override
  Future<dynamic> speak(String text, {bool focus = false}) async {
    said.add(text);
    return 1;
  }

  @override
  Future<dynamic> stop() async => 1;
}

/// Ava's own voice: what the server has for each line, and what was played.
class _Audio implements VoiceAudio {
  final lines = <String, String?>{};
  final fetched = <String>[];
  final played = <Uint8List>[];
  bool canPlay = true;
  Completer<String?>? slow;

  @override
  Future<String?> fetch(String text) {
    fetched.add(text);
    return slow?.future ?? Future.value(lines[text]);
  }

  @override
  Future<bool> play(Uint8List mp3, Duration maxWait) async {
    if (!canPlay) throw StateError('blocked');
    played.add(mp3);
    return true;
  }

  @override
  Future<void> stop() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Tts tts;
  late _Audio audio;
  late VoiceReply voice;
  setUp(() {
    tts = _Tts();
    audio = _Audio();
    voice = VoiceReply(tts: tts, audio: audio);
  });

  test('Ava says a line in her own voice when the server has one, and fetches it once', () async {
    audio.lines['Hi, I’m Ava.'] = 'AQID';
    await voice.speak('Hi, I’m Ava.');
    await voice.speak('Hi, I’m Ava.');
    expect(audio.played.map((b) => b.toList()), [[1, 2, 3], [1, 2, 3]]);
    expect(audio.fetched, ['Hi, I’m Ava.']);
    expect(tts.said, isEmpty);
  });

  test('a line the server already spoke plays without asking again', () async {
    await voice.speak('New or tokunbo?', 'BAU=');
    expect(audio.played.single.toList(), [4, 5]);
    expect(audio.fetched, isEmpty);
  });

  test('no voice from the server, or one that won’t play, falls back to the phone’s speech', () async {
    await voice.speak('Which area?');
    expect(tts.said, ['Which area?']);
    audio
      ..lines['Which colour?'] = 'AQID'
      ..canPlay = false;
    await voice.speak('Which colour?');
    expect(tts.said, ['Which area?', 'Which colour?']);
  });

  test('stopped while the voice was on its way: nothing is said', () async {
    audio.slow = Completer();
    final saying = voice.speak('I found 3 on Cleer.');
    await voice.stop();
    audio.slow!.complete('AQID');
    await saying;
    expect(audio.played, isEmpty);
    expect(tts.said, isEmpty);
    expect(voice.speaking.value, isFalse);
  });

  test('switched off: Ava says nothing and fetches nothing', () async {
    voice.muted.value = true;
    await voice.speak('Hi');
    expect(audio.fetched, isEmpty);
    expect(tts.said, isEmpty);
  });
}
