import 'package:cleer/ui/profile/account_security/widgets/phone_changed_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

/// Chidi moved his Cleer account to his WhatsApp Business number. The sheet says what now uses it.
void main() {
  const newPhone = '+2349052220000';

  test('numbers match however they were written', () {
    expect(sameNumber('+2348031110000', '08031110000'), isTrue);
    expect(sameNumber('234 803 111 0000', '+2348031110000'), isTrue);
    expect(sameNumber('+2348031110000', '+2349052220000'), isFalse);
    expect(sameNumber(null, '+2348031110000'), isFalse);
    expect(lastFour(newPhone), '•••0000');
  });

  testWidgets('WhatsApp and a shop that moved with the phone are listed, with nothing to do', (tester) async {
    await pumpScreen(tester, const Scaffold(body: PhoneChangedSheet(newPhone: newPhone, whatsappNumber: '•••0000', hasShop: true, shopNumber: newPhone)));
    expect(find.text('You now sign in with •••0000'), findsOneWidget);
    expect(find.text('Cleer on WhatsApp uses •••0000'), findsOneWidget);
    expect(find.text('Your shop’s order number is •••0000'), findsOneWidget);
    expect(find.byKey(const Key('phone-use-for-shop')), findsNothing);
  });

  testWidgets('a shop on another number is offered the new one in a tap, and then shows it', (tester) async {
    var saved = 0;
    await pumpScreen(tester, Scaffold(body: PhoneChangedSheet(newPhone: newPhone, hasShop: true, shopNumber: '+2347063330000',
        onUseForShop: () async { saved++; return true; })));
    expect(find.byKey(const Key('phone-moved-whatsapp')), findsNothing, reason: 'no WhatsApp connected');
    expect(find.byKey(const Key('phone-moved-shop')), findsNothing);
    await tester.tap(find.text('Use •••0000 for shop orders too'));
    await settle(tester);
    expect(saved, 1);
    expect(find.text('Your shop’s order number is •••0000'), findsOneWidget);
    expect(find.byKey(const Key('phone-use-for-shop')), findsNothing);
  });

  testWidgets('no shop, or a shop with no order number, offers nothing', (tester) async {
    await pumpScreen(tester, const Scaffold(body: PhoneChangedSheet(newPhone: newPhone)));
    expect(find.byKey(const Key('phone-moved-shop')), findsNothing);
    expect(find.byKey(const Key('phone-use-for-shop')), findsNothing);
    await pumpScreen(tester, Scaffold(body: PhoneChangedSheet(newPhone: newPhone, hasShop: true, onUseForShop: () async => true)));
    expect(find.byKey(const Key('phone-use-for-shop')), findsNothing);
  });
}
