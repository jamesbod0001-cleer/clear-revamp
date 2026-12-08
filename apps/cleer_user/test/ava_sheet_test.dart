// Ava's panel: opens over a screen, shows the words and her question, takes taps and typing, and hands back the result.
import 'package:cleer/ui/common/voice_capture.dart';
import 'package:cleer/ui/common/voice_orb.dart';
import 'package:cleer/ui/common/voice_reply.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/storefront/voice/ava_session.dart';
import 'package:cleer/ui/storefront/voice/ava_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'screenshots/harness.dart';

class _Mic implements VoiceMic {
  _Mic({this.ok = true});
  final bool ok;
  bool on = false;
  void Function()? end;
  String? clip;
  @override
  final ValueNotifier<double> level = ValueNotifier(0);
  @override
  bool spoke = false;
  @override
  bool get isRecording => on;
  @override
  Future<bool> start({void Function()? onLimit}) async {
    if (!ok) return false;
    on = true;
    end = onLimit;
    return true;
  }

  @override
  String? snapshot() => null;
  @override
  Future<String?> stop() async {
    on = false;
    final c = clip;
    clip = null;
    return c;
  }

  void say(String audio) {
    clip = audio;
    spoke = true;
    end?.call();
  }
}

void main() {
  Future<({_Mic mic, List<AvaResult?> results})> open(WidgetTester tester, {bool micOk = true, bool area = true, List<AvaQuestion> questions = const [], bool greet = false, bool still = false}) async {
    final mic = _Mic(ok: micOk);
    final results = <AvaResult?>[];
    final deps = AvaDeps(
      mic: mic,
      hear: (audio, {expect}) async => {'text': audio, 'product': expect == null ? audio : '', 'city': expect == 'place' ? audio : null, 'unsure': false},
      preview: (_) async => '',
      questions: (_, _) async => questions,
      speak: (_) async {},
      stopSpeaking: () async {},
      hasArea: () async => area,
      errorText: (_) => 'Something went wrong.',
    );
    await pumpScreen(
      tester,
      MediaQuery(
        data: MediaQueryData(size: const Size(390, 844), disableAnimations: still),
        child: Scaffold(
          body: Builder(
            builder: (c) => Center(
              child: FilledButton(
                onPressed: () async => results.add(await showModalBottomSheet<AvaResult>(context: c, isScrollControlled: true, builder: (_) => AvaSheet(hasArea: () async => area, deps: deps, greet: greet))),
                child: const Text('mic'),
              ),
            ),
          ),
        ),
      ),
      overrides: [voiceReplyProvider.overrideWithValue(VoiceReply.silent())],
    );
    await tester.tap(find.text('mic'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return (mic: mic, results: results);
  }

  testWidgets('Ava opens listening, and a clear request closes her with the result', (tester) async {
    final w = await open(tester);
    expect(find.text(tr.avaName), findsOneWidget);
    expect(find.text(tr.avaListening), findsOneWidget);
    expect(find.text(tr.avaHint), findsOneWidget);
    expect(tester.widget<VoiceOrb>(find.byType(VoiceOrb)).mode, VoiceOrbMode.listening);
    await snap(tester, 'ava_listening');
    w.mic.say('wig');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AvaSheet), findsNothing);
    expect(w.results.single!.product, 'wig');
  });

  testWidgets('her question shows with chips to tap, the words she heard, and a box to type in', (tester) async {
    final w = await open(tester, questions: const [AvaQuestion('condition', 'New or used?', ['New', 'Used', 'Either'])], area: false);
    w.mic.say('iPhone 13');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('New or used?'), findsOneWidget);
    expect(find.byKey(const ValueKey('ava-chip-Skip')), findsOneWidget);
    await snap(tester, 'ava_question');
    await tester.tap(find.byKey(const ValueKey('ava-chip-Used')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(AvaLines.where), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('ava-type')), 'Lekki');
    await tester.tap(find.byKey(const ValueKey('ava-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    final r = w.results.single!;
    expect(r.details, {'condition': 'Used'});
    expect(r.place!.name, 'Lekki');
    expect(r.searchText, 'iPhone 13 Used');
  });

  testWidgets('with no microphone she says so, and typing still works', (tester) async {
    final w = await open(tester, micOk: false);
    expect(find.text(AvaLines.noMic), findsOneWidget);
    expect(find.byKey(const ValueKey('ava-retry')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('ava-type')), '50kg rice');
    await tester.tap(find.byKey(const ValueKey('ava-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(w.results.single!.product, '50kg rice');
  });

  testWidgets('closing her turns the mic off and searches nothing', (tester) async {
    final w = await open(tester);
    expect(w.mic.on, isTrue);
    await tester.tap(find.byKey(const ValueKey('ava-close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(w.results, [null]);
    expect(w.mic.on, isFalse);
  });

  testWidgets('the voice switch is remembered for the visit, and reduced motion still draws the orb', (tester) async {
    await open(tester, still: true);
    expect(find.byType(VoiceOrb), findsOneWidget);
    expect(find.byTooltip(tr.avaVoiceOn), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ava-voice')));
    await tester.pump();
    expect(find.byTooltip(tr.avaVoiceOff), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ava-close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  });
}
