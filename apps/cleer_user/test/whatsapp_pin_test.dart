import 'dart:async';

import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/whatsapp/whatsapp_pin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

class _SignedOut extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
}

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

  testWidgets('the page reads top to bottom as the design: back to WhatsApp, the tick, then the PIN, and the app way out', (tester) async {
    Future<Map<String, dynamic>> api(String token, String action, [Map<String, dynamic> payload = const {}]) async => {
          'action': 'release', 'shortCode': 'ABCD-1234', 'item': 'iPhone 13', 'amount': '₦450,000', 'step': 'enter', 'locked': false,
          'chatLink': 'https://wa.me/2348000000001', 'appLink': 'https://testing.cleerpayments.com/agreements/details/d1?action=release'};
    await pumpScreen(tester, WhatsAppPinScreen(token: 'tok', api: api), size: const Size(390, 1200));
    expect(find.byKey(const ValueKey('wa-pin-back-top')), findsOneWidget);
    final tick = tester.getTopLeft(find.byKey(const ValueKey('wa-pin-have-item'))).dy;
    final pin = tester.getTopLeft(find.byKey(const ValueKey('wa-pin-enter'))).dy;
    final button = tester.getTopLeft(find.byKey(const ValueKey('wa-pin-release'))).dy;
    expect(tick < pin && pin < button, isTrue, reason: 'tick, PIN, then Release');
    expect(find.byKey(const ValueKey('wa-pin-use-app')), findsOneWidget, reason: 'always offered, not only for the password step');
    // The unlabeled PIN box is still named for screen readers.
    expect(find.bySemanticsLabel(RegExp('Enter your Cleer PIN')), findsWidgets);
  });

  testWidgets('a link that isn’t a Cleer site is never offered, and with no chat number there is no back link', (tester) async {
    Future<Map<String, dynamic>> api(String token, String action, [Map<String, dynamic> payload = const {}]) async => {
          'action': 'release', 'shortCode': 'ABCD-1234', 'item': 'iPhone 13', 'amount': '₦450,000', 'step': 'enter', 'locked': false,
          'appLink': 'https://cleerpayments.com.evil.io/agreements/details/d1'};
    await pumpScreen(tester, WhatsAppPinScreen(token: 'tok', api: api));
    expect(find.byKey(const ValueKey('wa-pin-use-app')), findsNothing);
    expect(find.byKey(const ValueKey('wa-pin-back-top')), findsNothing);
  });

  testWidgets('offline or a failed call shows Try again and keeps the PIN out of the error', (tester) async {
    var fail = true;
    Future<Map<String, dynamic>> api(String token, String action, [Map<String, dynamic> payload = const {}]) async {
      if (fail) throw Exception('SocketException: Failed host lookup');
      return {'action': 'release', 'shortCode': 'ABCD-1234', 'item': 'iPhone 13', 'amount': '₦450,000', 'step': 'enter', 'locked': false};
    }

    await pumpScreen(tester, WhatsAppPinScreen(token: 'tok', api: api), overrides: [authUseCaseProvider.overrideWith(_SignedOut.new)]);
    expect(find.textContaining('SocketException'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.byKey(const ValueKey('wa-pin-enter')), findsOneWidget);
  });

  testWidgets('a wrong PIN clears the box and says so; a locked PIN can’t be typed', (tester) async {
    var locked = false;
    Future<Map<String, dynamic>> api(String token, String action, [Map<String, dynamic> payload = const {}]) async {
      if (action == 'release') throw WhatsAppPinError('That PIN isn’t right. 2 tries left.', 'PIN_WRONG');
      return {'action': 'release', 'shortCode': 'ABCD-1234', 'item': 'iPhone 13', 'amount': '₦450,000', 'step': 'enter', 'locked': locked};
    }

    await pumpScreen(tester, WhatsAppPinScreen(token: 'tok', api: api), size: const Size(390, 1200));
    await tester.tap(find.byKey(const ValueKey('wa-pin-have-item')));
    await tester.enterText(find.byKey(const ValueKey('wa-pin-enter')), '111111');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('wa-pin-release')));
    await settle(tester);
    expect(find.text('That PIN isn’t right. 2 tries left.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('wa-pin-enter'))).controller!.text, isEmpty);

    locked = true;
    await pumpScreen(tester, WhatsAppPinScreen(key: const ValueKey('again'), token: 'tok2', api: api), size: const Size(390, 1200));
    expect(tester.widget<TextField>(find.byKey(const ValueKey('wa-pin-enter'))).enabled, isFalse);
  });
  testWidgets('a bank link shows the account in full and adds it with the PIN alone, with no deal and no tick box', (tester) async {
    final calls = <List<Object?>>[];
    Future<Map<String, dynamic>> api(String token, String action, [Map<String, dynamic> payload = const {}]) async {
      calls.add([action, payload]);
      final view = {'action': 'bank', 'bankName': 'GTBank', 'accountNumber': '0123456789', 'accountName': 'ADA OBI',
        'step': 'enter', 'locked': false, 'chatLink': 'https://wa.me/2348000000001'};
      return action == 'bankSave' ? {...view, 'step': 'done'} : view;
    }

    await pumpScreen(tester, WhatsAppPinScreen(token: 'tok', api: api), size: const Size(390, 900));
    expect(find.text('Add this bank account'), findsOneWidget);
    expect(find.text('GTBank'), findsOneWidget);
    expect(find.text('0123456789'), findsOneWidget);
    expect(find.text('ADA OBI'), findsOneWidget);
    expect(find.byKey(const ValueKey('wa-pin-have-item')), findsNothing);
    final add = find.byKey(const ValueKey('wa-pin-release'));
    expect(tester.widget<FilledButton>(add).onPressed, isNull, reason: 'nothing is added without the PIN');
    await tester.enterText(find.byKey(const ValueKey('wa-pin-enter')), '482913');
    await tester.pump();
    await snap(tester, 'wa-bank-enter');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await settle(tester);
    expect(calls.last, ['bankSave', {'pin': '482913'}]);
    expect(find.text('Bank account added'), findsOneWidget);
    expect(find.text('GTBank · 0123456789'), findsOneWidget);
    await snap(tester, 'wa-bank-done');
  });
}
