// Ava's conversation for a spoken product search, run with a fake mic, server and voice.
import 'dart:async';

import 'package:cleer/ui/common/voice_capture.dart';
import 'package:cleer/ui/storefront/voice/ava_session.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _Mic implements VoiceMic {
  bool ok = true;
  bool recording = false;
  @override
  bool spoke = false;
  void Function()? _end;
  String? clip;
  int starts = 0;
  final _level = ValueNotifier<double>(0);
  @override
  ValueListenable<double> get level => _level;
  @override
  bool get isRecording => recording;
  @override
  Future<bool> start({void Function()? onLimit}) async {
    if (!ok) return false;
    starts++;
    recording = true;
    spoke = false;
    _end = onLimit;
    return true;
  }

  @override
  String? snapshot() => recording && spoke ? 'so-far' : null;
  @override
  Future<String?> stop() async {
    recording = false;
    final c = clip;
    clip = null;
    return c;
  }

  /// The buyer says something and goes quiet.
  void say(String audio) {
    spoke = true;
    clip = audio;
    _end?.call();
  }

  void quiet() {
    clip = null;
    _end?.call();
  }
}

class _World {
  final mic = _Mic();
  final spoken = <String>[];

  /// Lines that came already spoken by the server (Ava's own voice).
  final voiced = <String>[];

  /// Every server turn: what was said or typed, and the conversation sent with it.
  final turns = <(String, Map<String, dynamic>)>[];
  final replies = <String, Map<String, dynamic>>{};
  Object? failWith;
  bool area = true;
  bool speaking = false;
  int micStartsWhileSpeaking = 0;
  int previews = 0;
  String previewText = 'I need a';
  Completer<String>? slowPreview;

  AvaDeps get deps => AvaDeps(
        mic: mic,
        turn: ({audio, text, required state}) async {
          final said = audio ?? text!;
          turns.add((said, state));
          if (failWith != null) throw failWith!;
          final product = '${state['product'] ?? ''}';
          return {
            'said': [...state['said'] as List, said],
            'asked': state['asked'],
            ...replies[said] ?? {'text': said, 'product': product.isEmpty ? said : product, 'city': null, 'unsure': false, 'reply': null},
          };
        },
        preview: (audio) {
          previews++;
          return slowPreview?.future ?? Future.value(previewText);
        },
        speak: (text, [audio]) async {
          spoken.add(text);
          if (audio != null) voiced.add(audio);
          speaking = true;
          if (mic.recording) micStartsWhileSpeaking++;
          await Future<void>.delayed(const Duration(milliseconds: 300));
          speaking = false;
        },
        stopSpeaking: () async {},
        hasArea: () async => area,
        errorText: (e) => 'Something went wrong.',
      );
}

void main() {
  /// Runs [body] with fake time; `go` lets pending work and timers finish.
  void run(void Function(_World w, AvaSession s, void Function([int ms]) go) body, {bool greet = false}) => fakeAsync((clock) {
        final w = _World();
        final s = AvaSession(w.deps, greet: greet);
        void go([int ms = 400]) => clock.elapse(Duration(milliseconds: ms));
        body(w, s, go);
        unawaited(s.close());
        clock.flushMicrotasks();
      });

  test('a clear request with a known area is done in one turn, with no questions', () => run((w, s, go) {
        unawaited(s.start());
        go();
        expect(s.stage, AvaStage.listening);
        expect(w.spoken, isEmpty, reason: 'no greeting after the first time');
        w.replies['a1'] = {'text': 'I need a black wig, 18 inches', 'product': 'wig', 'details': {'colour': 'black', 'size': '18 inches'}, 'city': null, 'unsure': false, 'reply': null};
        w.mic.say('a1');
        go();
        expect(s.stage, AvaStage.done);
        expect(w.turns, hasLength(1), reason: 'one server call for the whole request');
        expect(w.turns.single.$2['areaKnown'], isTrue);
        expect(s.result!.product, 'wig');
        expect(s.result!.details, {'colour': 'black', 'size': '18 inches'});
        expect(s.result!.searchText, 'wig 18 inches black');
        expect(s.result!.needsEdit, isFalse);
        expect(s.words, 'I need a black wig, 18 inches');
        expect(w.spoken, isEmpty, reason: 'Ava doesn’t read out a form');
      }));

  test('the first time, Ava says who she is, and only then opens the mic', () => run((w, s, go) {
        unawaited(s.start());
        go(100);
        expect(s.stage, AvaStage.asking);
        expect(s.question, AvaLines.hello);
        expect(w.mic.recording, isFalse, reason: 'Ava never records her own voice');
        go();
        expect(s.stage, AvaStage.listening);
        expect(w.spoken, [AvaLines.hello]);
      }, greet: true));

  test('when something is missing, Ava asks once in her own words, then searches with the answer', () => run((w, s, go) {
        w.area = false;
        unawaited(s.start());
        go();
        w.replies['a1'] = {'text': 'I need phone', 'product': 'phone', 'city': null, 'unsure': false, 'reply': 'Okay o, which phone, and which area?', 'chips': ['iPhone', 'Samsung'], 'asked': ['Okay o, which phone, and which area?']};
        w.mic.say('a1');
        go();
        expect(s.question, 'Okay o, which phone, and which area?');
        expect(w.spoken.last, 'Okay o, which phone, and which area?');
        expect(s.chips, ['iPhone', 'Samsung']);
        expect(s.offerPickArea, isTrue, reason: 'the area is still unknown');
        go();
        expect(s.stage, AvaStage.listening);
        expect(w.micStartsWhileSpeaking, 0);
        w.replies['a2'] = {'text': 'Samsung A15 for Ikeja', 'product': 'Samsung A15', 'city': 'Ikeja', 'unsure': false, 'reply': null};
        w.mic.say('a2');
        go();
        expect(w.turns.last.$2['product'], 'phone');
        expect(w.turns.last.$2['said'], ['a1']);
        expect(w.turns.last.$2['asked'], ['Okay o, which phone, and which area?']);
        expect(s.stage, AvaStage.done);
        expect(s.result!.product, 'Samsung A15');
        expect(s.result!.place!.name, 'Ikeja');
      }));

  test('a follow-up the server already spoke plays in Ava’s own voice; without one the phone speaks it', () => run((w, s, go) {
        unawaited(s.start());
        go();
        w.replies['a1'] = {'text': 'iPhone 13', 'product': 'iPhone 13', 'unsure': false, 'reply': 'New or tokunbo?', 'voice': 'bXAz'};
        w.mic.say('a1');
        go();
        expect(w.spoken.last, 'New or tokunbo?');
        expect(w.voiced, ['bXAz']);
        go();
        w.replies['a2'] = {'text': 'Tokunbo', 'product': 'iPhone 13', 'unsure': false, 'reply': 'Which colour?', 'voice': null};
        w.mic.say('a2');
        go();
        expect(w.spoken.last, 'Which colour?');
        expect(w.voiced, ['bXAz'], reason: 'no voice from the server: the phone’s own speech says it');
      }));

  test('a tapped chip answers the question', () => run((w, s, go) {
        unawaited(s.start());
        go();
        w.replies['a1'] = {'text': 'iPhone 13', 'product': 'iPhone 13', 'unsure': false, 'reply': 'New or tokunbo?', 'chips': ['New', 'Tokunbo']};
        w.mic.say('a1');
        go();
        w.replies['Tokunbo'] = {'text': 'Tokunbo', 'product': 'iPhone 13', 'details': {'condition': 'Tokunbo'}, 'unsure': false, 'reply': null};
        unawaited(s.answer('Tokunbo'));
        go();
        expect(s.result!.details, {'condition': 'Tokunbo'});
        expect(s.result!.searchText, 'iPhone 13 Tokunbo');
      }));

  test('saying nothing to the follow-up searches with what Ava has', () => run((w, s, go) {
        unawaited(s.start());
        go();
        w.replies['a1'] = {'text': 'wig', 'product': 'wig', 'unsure': false, 'reply': 'Which length?'};
        w.mic.say('a1');
        go();
        go();
        w.mic.quiet();
        go();
        expect(s.stage, AvaStage.done);
        expect(s.result!.product, 'wig');
      }));

  test('unsure words Ava never said back go in the box to check; after a follow-up they don’t', () {
    run((w, s, go) {
      w.replies['a1'] = {'text': 'week', 'product': 'week', 'unsure': true, 'reply': null};
      unawaited(s.start());
      go();
      w.mic.say('a1');
      go();
      expect(s.result!.needsEdit, isTrue);
      expect(s.result!.note, AvaLines.checkHeard);
    });
    run((w, s, go) {
      w.replies['a1'] = {'text': 'week', 'product': 'wig', 'unsure': true, 'reply': 'A wig, nice. What length?'};
      w.replies['a2'] = {'text': '18 inches', 'product': 'wig', 'details': {'size': '18 inches'}, 'unsure': false, 'reply': null};
      unawaited(s.start());
      go();
      w.mic.say('a1');
      go(1000);
      w.mic.say('a2');
      go();
      expect(s.result!.needsEdit, isFalse);
    });
  });

  test('a place said with the request is used without asking', () => run((w, s, go) {
        w.area = false;
        w.replies['a1'] = {'text': 'wig in Ikeja', 'product': 'wig', 'city': 'Ikeja', 'unsure': false, 'reply': null};
        unawaited(s.start());
        go();
        w.mic.say('a1');
        go();
        expect(s.stage, AvaStage.done);
        expect(s.result!.place!.name, 'Ikeja');
      }));

  test('a place Ava doesn’t know is shown to check, not searched', () => run((w, s, go) {
        w.area = false;
        w.replies['a1'] = {'text': 'wig in lucky', 'product': 'wig', 'city': 'lucky', 'unsure': false, 'reply': null};
        unawaited(s.start());
        go();
        w.mic.say('a1');
        go();
        expect(s.stage, AvaStage.done);
        expect(s.result!.typedArea, 'lucky');
        expect(s.result!.needsEdit, isTrue);
        expect(s.result!.place, isNull);
      }));

  test('no area and none given: Find a product asks the buyer to pick one', () => run((w, s, go) {
        w.area = false;
        unawaited(s.start());
        go();
        w.mic.say('wig');
        go();
        expect(s.stage, AvaStage.done);
        expect(s.result!.pickArea, isTrue);
      }));

  test('“Pick area” hands the search back with the area still to choose', () => run((w, s, go) {
        w.area = false;
        w.replies['a1'] = {'text': 'wig', 'product': 'wig', 'unsure': false, 'reply': 'Okay! Which area should I check?'};
        unawaited(s.start());
        go();
        w.mic.say('a1');
        go();
        unawaited(s.pickAreaByHand());
        go();
        expect(s.result!.pickArea, isTrue);
        expect(s.result!.product, 'wig');
        expect(w.mic.recording, isFalse);
      }));

  test('live words: shown while speaking, six at most, and a late one never replaces the final words', () => run((w, s, go) {
        unawaited(s.start());
        go(100);
        go(1500);
        expect(w.previews, 0, reason: 'nothing to show until they speak');
        w.mic.spoke = true;
        go(1500);
        expect(s.words, 'I need a');
        go(1500 * 10);
        expect(w.previews, AvaSession.maxPreviews);
      }));

  test('a slow preview that lands after the recording ended is dropped', () => run((w, s, go) {
        unawaited(s.start());
        go(100);
        w.mic.spoke = true;
        w.slowPreview = Completer<String>();
        go(1500);
        w.replies['a1'] = {'text': 'I need a wig', 'product': 'wig', 'city': null, 'unsure': false};
        w.mic.say('a1');
        go();
        w.slowPreview!.complete('I need a week');
        go();
        expect(s.words, 'I need a wig');
      }));

  test('no microphone: Ava says so, and a typed request still works, even with the server down', () => run((w, s, go) {
        w.mic.ok = false;
        unawaited(s.start());
        go();
        expect(s.stage, AvaStage.failed);
        expect(s.note, AvaLines.noMic);
        w.failWith = Exception('offline');
        unawaited(s.answer('wig'));
        go();
        expect(s.stage, AvaStage.done);
        expect(s.result!.product, 'wig');
      }));

  test('nothing heard, or words Ava can’t make out, are said plainly', () => run((w, s, go) {
        unawaited(s.start());
        go();
        w.mic.quiet();
        go();
        expect(s.note, AvaLines.heardNothing);
        unawaited(s.retry());
        go();
        w.replies['a1'] = {'text': 'mm', 'product': '', 'city': null, 'unsure': false};
        w.mic.say('a1');
        go();
        expect(s.note, AvaLines.notClear);
      }));

  test('closing drops a reply still on its way and turns the mic off', () => run((w, s, go) {
        unawaited(s.start());
        go();
        w.mic.clip = 'a1';
        w.mic.spoke = true;
        unawaited(s.stopListening());
        unawaited(s.close());
        go();
        expect(s.result, isNull);
        expect(w.mic.recording, isFalse);
      }));
}
