import 'package:cleer/ui/whatsapp/whatsapp_pin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

void main() {
  testWidgets('the buyer sees who is paid and must tick that they have the item before releasing', (tester) async {
    final calls = <List<Object?>>[];
    Future<Map<String, dynamic>> api(String token, String action, [Map<String, dynamic> payload = const {}]) async {
      calls.add([action, payload]);
      final view = {'action': 'release', 'shortCode': 'ABCD-1234', 'item': 'iPhone 13, 128GB', 'amount': '₦450,000',
        'seller': 'Tunde Bakare', 'step': 'enter', 'locked': false, 'chatLink': 'https://wa.me/2348000000001'};
      return action == 'release' ? {...view, 'step': 'done'} : view;
    }

    await pumpScreen(tester, WhatsAppPinScreen(token: 'tok', api: api), size: const Size(390, 900));
    expect(find.text('Release ₦450,000 to Tunde Bakare'), findsOneWidget);
    expect(find.textContaining('It’s a scam'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('wa-pin-enter')), '482913');
    await tester.pump();
    final release = find.byKey(const ValueKey('wa-pin-release'));
    expect(tester.widget<FilledButton>(release).onPressed, isNull, reason: 'no release without the tick');
    await snap(tester, 'wa-pin-enter');

    await tester.tap(find.byKey(const ValueKey('wa-pin-have-item')));
    await tester.pump();
    expect(tester.widget<FilledButton>(release).onPressed, isNotNull);
    await tester.ensureVisible(release);
    await tester.tap(release);
    await settle(tester);
    expect(calls.last, ['release', {'haveItem': true, 'pin': '482913'}]);
    expect(find.text('Payment released'), findsOneWidget);
  });

  testWidgets('a service deal asks the buyer to confirm the work is done', (tester) async {
    Future<Map<String, dynamic>> api(String token, String action, [Map<String, dynamic> payload = const {}]) async =>
        {'action': 'release', 'shortCode': 'SVC-1', 'item': 'Plumbing repair', 'amount': '₦30,000', 'step': 'enter', 'locked': false, 'service': true};
    await pumpScreen(tester, WhatsAppPinScreen(token: 'tok', api: api));
    expect(find.text('The work is done and I’ve checked it'), findsOneWidget);
    expect(find.text('Release ₦30,000 to the seller'), findsOneWidget, reason: 'no name when it is unknown');
  });
}
