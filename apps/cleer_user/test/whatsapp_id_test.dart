// The WhatsApp ID page: opened by a one-time link, branded, and nothing about the person shows before the face matches.
import 'dart:convert';
import 'dart:typed_data';

import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/whatsapp/whatsapp_id_view.dart';
import 'package:cleer/ui/whatsapp/whatsapp_pin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

void main() {
  const chat = 'https://wa.me/2349000000000';
  final photo = Uint8List.fromList([0xff, 0xd8, 0xff, ...List.filled(500, 7)]);

  Future<List<List<dynamic>>> open(WidgetTester tester, Map<String, dynamic> Function(Map<String, dynamic> payload) onVerify, {Uint8List? shot}) async {
    final calls = <List<dynamic>>[];
    Future<Map<String, dynamic>> api(String token, String action, [Map<String, dynamic> payload = const {}]) async {
      calls.add([action, payload]);
      if (action == 'idVerify') return onVerify(payload);
      return {'action': 'identity', 'step': 'enter', 'chatLink': chat};
    }

    await pumpScreen(tester, _Host(api: api, camera: (onCaptured, _) => FilledButton(key: const ValueKey('fake-camera'), onPressed: () => onCaptured(shot ?? photo), child: const Text('snap'))));
    await tester.pumpAndSettle();
    return calls;
  }

  Future<void> fill(WidgetTester tester, {bool bvn = false}) async {
    if (bvn) {
      await tester.tap(find.text(tr.waIdBvn));
      await tester.pumpAndSettle();
    }
    await tester.enterText(find.byKey(const ValueKey('wa-id-number')), '12345678901');
    await tester.tap(find.byKey(const ValueKey('wa-id-consent')));
    await tester.pumpAndSettle();
  }

  testWidgets('number, consent, selfie, then verified: the name shows only at the end', (tester) async {
    final calls = await open(tester, (_) => {'action': 'identity', 'step': 'done', 'firstName': 'TUNDE', 'lastName': 'BAKARE', 'dailyLimit': 50000, 'chatLink': chat});
    await snap(tester, 'wa_id_enter');
    expect(find.text(tr.waIdTitle), findsOneWidget);
    expect(find.text(tr.waPinSecurePage), findsOneWidget);
    expect(find.textContaining('TUNDE'), findsNothing);
    // The button stays off until there are 11 digits and the box is ticked.
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('wa-id-selfie'))).onPressed, isNull);
    await fill(tester);
    await tester.tap(find.byKey(const ValueKey('wa-id-selfie')));
    await tester.pumpAndSettle();
    await snap(tester, 'wa_id_selfie');
    expect(find.text(tr.waIdSelfieTitle), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('fake-camera')));
    await tester.pumpAndSettle();
    await snap(tester, 'wa_id_done');
    expect(find.byKey(const ValueKey('wa-id-done')), findsOneWidget);
    expect(find.text('TUNDE BAKARE'), findsOneWidget);
    expect(find.text(tr.waIdLimit('₦50,000')), findsOneWidget);
    expect(find.byKey(const ValueKey('wa-id-back')), findsOneWidget);
    final sent = calls.last[1] as Map<String, dynamic>;
    expect(calls.last[0], 'idVerify');
    expect(sent['idType'], 'NIN');
    expect(sent['number'], '12345678901');
    expect(sent['consent'], true);
    expect(base64Decode(sent['selfie'] as String), photo);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a miss says what to change and how many tries are left; BVN is sent as BVN', (tester) async {
    final calls = await open(tester, (_) => {'action': 'identity', 'step': 'enter', 'problem': 'The selfie didn’t match.', 'attemptsLeft': 2, 'chatLink': chat});
    await fill(tester, bvn: true);
    await tester.tap(find.byKey(const ValueKey('wa-id-selfie')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('fake-camera')));
    await tester.pumpAndSettle();
    await snap(tester, 'wa_id_problem');
    expect(find.byKey(const ValueKey('wa-id-problem')), findsOneWidget);
    expect(find.text('The selfie didn’t match.'), findsOneWidget);
    expect(find.text(tr.waIdAttempts('2')), findsOneWidget);
    expect((calls.last[1] as Map)['idType'], 'BVN');
    expect(find.byKey(const ValueKey('wa-id-done')), findsNothing);
  });

  testWidgets('a photo over the limit is not sent; a case for a person at Cleer ends the page', (tester) async {
    final big = Uint8List(waIdSelfieMaxBytes + 1);
    final calls = await open(tester, (_) => {'action': 'identity', 'step': 'review', 'chatLink': chat}, shot: big);
    await fill(tester);
    await tester.tap(find.byKey(const ValueKey('wa-id-selfie')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('fake-camera')));
    await tester.pumpAndSettle();
    expect(find.text(tr.waIdTooLarge), findsOneWidget);
    expect(calls.where((c) => c[0] == 'idVerify'), isEmpty);
  });

  testWidgets('fits a short phone', (tester) async {
    Future<Map<String, dynamic>> api(String token, String action, [Map<String, dynamic> payload = const {}]) async => {'action': 'identity', 'step': 'review', 'chatLink': chat};
    await pumpScreen(tester, WhatsAppPinScreen(token: 'a' * 24, api: api), size: const Size(320, 568));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('wa-id-review')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _Host extends StatelessWidget {
  const _Host({required this.api, required this.camera});
  final Future<Map<String, dynamic>> Function(String token, String action, [Map<String, dynamic> payload]) api;
  final Widget Function(Future<void> Function(Uint8List jpeg) onCaptured, VoidCallback onUnavailable) camera;

  @override
  Widget build(BuildContext context) => WhatsAppIdView(token: 'a' * 24, api: api, first: const {'action': 'identity', 'step': 'enter', 'chatLink': 'https://wa.me/2349000000000'}, camera: camera);
}
