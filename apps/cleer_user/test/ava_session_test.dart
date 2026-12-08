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
  final heard = <(String, String?)>[];
  final replies = <String, Map<String, dynamic>>{};
  List<AvaQuestion> questions = const [];
  bool area = true;
  bool speaking = false;
  int micStartsWhileSpeaking = 0;
  int previews = 0;
  String previewText = 'I need a';
  Completer<String>? slowPreview;

  AvaDeps get deps => AvaDeps(
        mic: mic,
        hear: (audio, {expect}) async {
          heard.add((audio, expect));
          return replies[audio] ?? {'text': audio, 'product': expect == null ? audio : '', 'city': expect == 'place' ? audio : null, 'unsure': false};
        },
        preview: (audio) {
          previews++;
          return slowPreview?.future ?? Future.value(previewText);
        },
        questions: (product, said) async => questions,
        speak: (text) async {
          spoken.add(text);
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

  test('a clear request with a known area is done in one go', () => run((w, s, go) {
        unawaited(s.start());
        go();
        expect(s.stage, AvaStage.listening);
        expect(w.spoken, isEmpty, reason: 'no greeting after the first time');
        w.replies['a1'] = {'text': 'I need a wig', 'product': 'wig', 'city': null, 'unsure': false};
        w.mic.say('a1');
        go();
        expect(s.stage, AvaStage.done);
        expect(s.result!.product, 'wig');
        expect(s.result!.needsEdit, isFalse);
        expect(s.words, 'I need a wig');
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

  test('unsure: “Did you say…?” then yes searches, no asks again, anything else is the new request', () => run((w, s, go) {
        w.replies['a1'] = {'text': 'week', 'product': 'week', 'city': null, 'unsure': true};
        unawaited(s.start());
        go();
        w.mic.say('a1');
        go();
        expect(s.question, AvaLines.didYouSay('week'));
        expect(s.chips, ['Yes', 'No']);
        expect(s.stage, AvaStage.listening);
        w.mic.say('No');
        go();
        expect(w.heard.last, ('No', 'confirm'));
        expect(s.question, AvaLines.whatNeed);
        w.replies['a2'] = {'text': 'wig', 'product': 'wig', 'city': null, 'unsure': true};
        w.mic.say('a2');
        go();
        expect(s.question, AvaLines.didYouSay('wig'));
        w.mic.say('na so');
        go();
        expect(s.stage, AvaStage.done);
        expect(s.result!.product, 'wig');
      }));

  test('unsure and they say it again: that is the request', () => run((w, s, go) {
        w.replies['a1'] = {'text': 'week', 'product': 'week', 'city': null, 'unsure': true};
        unawaited(s.start());
        go();
        w.mic.say('a1');
        go();
        w.mic.say('human hair wig');
        go();
        expect(s.result!.product, 'human hair wig');
      }));

  test('two wrong guesses in a row: the words go in the box to correct', () => run((w, s, go) {
        w.replies['a1'] = {'text': 'week', 'product': 'week', 'city': null, 'unsure': true};
        unawaited(s.start());
        go();
        for (var i = 0; i < 2; i++) {
          w.mic.say('a1');
          go();
          w.mic.say('no');
          go();
        }
        expect(s.stage, AvaStage.done);
        expect(s.result!.needsEdit, isTrue);
        expect(s.result!.note, AvaLines.checkHeard);
      }));

  test('Ava asks up to three details, takes spoken, tapped and skipped answers, and keeps them', () => run((w, s, go) {
        w.questions = const [AvaQuestion('size', 'What size?'), AvaQuestion('colour', 'What colour?'), AvaQuestion('budget', 'What’s your budget?'), AvaQuestion('when', 'How soon?')];
        unawaited(s.start());
        go();
        w.mic.say('wig');
        go();
        expect(s.question, 'What size?');
        expect(s.chips, ['Skip']);
        w.mic.say('18 inches');
        go();
        expect(w.heard.last, ('18 inches', 'detail'));
        expect(s.question, 'What colour?');
        unawaited(s.answer('Skip'));
        go();
        expect(s.question, 'What’s your budget?');
        unawaited(s.answer('40k'));
        go();
        expect(s.stage, AvaStage.done, reason: 'three questions at most');
        expect(s.result!.details, {'size': '18 inches', 'budget': '40k'});
        expect(s.result!.searchText, 'wig 18 inches', reason: 'budget is not a search word');
        expect(w.micStartsWhileSpeaking, 0);
      }));

  test('saying nothing to a detail question moves on', () => run((w, s, go) {
        w.questions = const [AvaQuestion('size', 'What size?')];
        unawaited(s.start());
        go();
        w.mic.say('wig');
        go();
        w.mic.quiet();
        go();
        expect(s.stage, AvaStage.done);
        expect(s.result!.details, isEmpty);
      }));

  test('no area known: Ava asks where, and a known place is used', () => run((w, s, go) {
        w.area = false;
        unawaited(s.start());
        go();
        w.mic.say('wig');
        go();
        expect(s.question, AvaLines.where);
        w.replies['p'] = {'text': 'in Lekki', 'product': '', 'city': 'Lekki', 'unsure': false};
        w.mic.say('p');
        go();
        expect(w.heard.last, ('p', 'place'));
        expect(s.result!.place!.name, 'Lekki');
      }));

  test('a place said with the request is used without asking', () => run((w, s, go) {
        w.area = false;
        w.replies['a1'] = {'text': 'wig in Ikeja', 'product': 'wig', 'city': 'Ikeja', 'unsure': false};
        unawaited(s.start());
        go();
        w.mic.say('a1');
        go();
        expect(s.stage, AvaStage.done);
        expect(s.result!.place!.name, 'Ikeja');
      }));

  test('a place Ava doesn’t know: one more try with “pick it”, then it is shown to check, not searched', () => run((w, s, go) {
        w.area = false;
        w.replies['a1'] = {'text': 'wig in lucky', 'product': 'wig', 'city': 'lucky', 'unsure': false};
        unawaited(s.start());
        go();
        w.mic.say('a1');
        go();
        expect(s.question, AvaLines.whereHeard('lucky'));
        w.mic.say('lucky');
        go();
        expect(s.question, AvaLines.whereAgain('lucky'));
        expect(s.offerPickArea, isTrue);
        w.mic.say('lucky');
        go();
        expect(s.stage, AvaStage.done);
        expect(s.result!.typedArea, 'lucky');
        expect(s.result!.needsEdit, isTrue);
        expect(s.result!.place, isNull);
      }));

  test('“Pick area” hands the search back with the area still to choose', () => run((w, s, go) {
        w.area = false;
        unawaited(s.start());
        go();
        w.mic.say('wig');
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

  test('no microphone: Ava says so, and a typed request still works', () => run((w, s, go) {
        w.mic.ok = false;
        unawaited(s.start());
        go();
        expect(s.stage, AvaStage.failed);
        expect(s.note, AvaLines.noMic);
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
        w.replies['a1'] = {'text': '', 'product': '', 'city': null, 'unsure': false};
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

  test('yes, no and skip are understood in the languages Cleer hears', () {
    for (final y in ['Yes', 'yeah.', 'Na so', 'Bẹẹni', 'Eh', 'Yes please']) {
      expect(avaYesNo(y), isTrue, reason: y);
    }
    for (final n in ['No', 'Nope', 'Rárá', 'Mba', 'no be so', 'No, a wig']) {
      expect(avaYesNo(n), isFalse, reason: n);
    }
    expect(avaYesNo('human hair wig'), isNull);
    for (final k in ['Skip', 'anything', 'Any', 'I don’t know', 'no']) {
      expect(avaSkips(k), isTrue, reason: k);
    }
    expect(avaSkips('black'), isFalse);
  });
}
