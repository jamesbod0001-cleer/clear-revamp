import 'package:cleer/domain/providers/guest_pay/guest_pay_provider.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/ui/payment_links/guest/guest_checkout_screens.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

// Pay without an account (PayBtn-6/7), switched off in the app until CleerRules.guestPayOn. Shown here as when on.
const _link = PaymentLink(id: 'l1', title: 'Wireless headphones', slug: 'headphones', handle: 'tunde', amount: 25000);
const _tall = Size(390, 2000);

class _Calls {
  final log = <String>[];
}

GuestPayApi _fake(_Calls c, {bool badLink = false}) => GuestPayApi((kind, params) async {
      c.log.add(kind);
      switch (kind) {
        case 'guestCodeStart':
          return {'sentTo': '0803 ••• 4567'};
        case 'guestCodeCheck':
          return {'session': 'phone-session'};
        case 'guestTrack':
          if (badLink) throw Exception('NOT_FOUND');
          return {'description': 'Wireless headphones', 'amount': 25000, 'step': 'PAID', 'number': '0803 ••• 4567'};
        case 'guestNotMe':
          return {'stopped': true, 'paid': true};
        case 'guestQuote':
          return {'quotes': [{'providerName': 'Kwik', 'etaHours': 4, 'price': 2000, 'quoteToken': 'tok'}]};
      }
      return {};
    });

void main() {
  test('guest pay is switched off, and only fixed-price links could use it', () {
    expect(CleerRules.guestPayOn, isFalse);
    expect(guestPayAllowed(_link), isFalse);
    expect(guestPhone('0803 123 4567'), '+2348031234567');
    expect(guestPhone('+234 803 123 4567'), '+2348031234567');
    expect(guestPhone('8031234567'), '+2348031234567');
    expect(guestPhone('+447700900123'), isNull, reason: 'Nigerian numbers only');
    expect(guestPhone('0803'), isNull);
  });

  testWidgets('PayBtn-6: number and address, collect it, the total with the Cleer fee and the held-money note', (tester) async {
    await pumpScreen(tester, const GuestCheckoutScreen(link: _link), size: _tall);
    expect(find.text('1 · Where should it go?'), findsOneWidget);
    expect(find.text('We text you the tracking link. Your delivery code is on it.'), findsOneWidget);
    expect(find.text('₦25,775'), findsOneWidget, reason: 'item plus the Cleer fee (2.5% + ₦150)');
    expect(find.text('Your money is held by Cleer, not sent to the seller, until you confirm you got it.'), findsOneWidget);
    expect(find.text('Without an account you can pay up to ₦30,000 a day.'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget, reason: 'the number is confirmed before anything is paid');
  });

  test('rider prices are read with the token only this guest can commit', () async {
    final riders = await _fake(_Calls()).quote('s', linkId: 'l1', address: const {'state': 'Lagos'});
    expect(riders.single.name, 'Kwik');
    expect(riders.single.price, 2000);
    expect(riders.single.token, 'tok');
  });

  testWidgets('PayBtn-7: paid and held, what happens now, the texted number, track and create account', (tester) async {
    await pumpScreen(tester, const GuestPaidScreen(amount: 25500, sellerFirstName: 'Tunde', number: '0803 ••• 4567', track: 'https://example.com/o/X?k=y'), size: _tall);
    expect(find.text('Paid. You don’t need to do anything else'), findsWidgets);
    expect(find.text('₦25,500 is held safely. Tunde has your order and address.'), findsOneWidget);
    expect(find.text('You paid · held safely'), findsOneWidget);
    expect(find.text('You check it and give your code'), findsOneWidget);
    expect(find.text('Only then is Tunde paid'), findsOneWidget);
    expect(find.text('We texted 0803 ••• 4567'), findsOneWidget);
    expect(find.text('Track my order'), findsOneWidget);
    expect(find.text('Create my account'), findsOneWidget);
  });

  testWidgets('the order page shows where it is, and “This wasn’t me” stops it', (tester) async {
    final calls = _Calls();
    await pumpScreen(tester, const GuestOrderScreen(shortCode: 'HEAD-45AB-CD12', trackKey: 'k'), size: _tall,
        overrides: [guestPayApiProvider.overrideWithValue(_fake(calls))]);
    expect(find.text('Paid · held safely'), findsOneWidget);
    expect(find.text('Texts go to 0803 ••• 4567'), findsOneWidget);
    await tester.tap(find.byKey(const Key('guest-not-me')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('guest-not-me-yes')));
    await settle(tester);
    expect(calls.log, contains('guestNotMe'));
    expect(find.text('Thank you. The order is stopped and a person at Cleer will check it.'), findsOneWidget);
  });

  testWidgets('a wrong or old tracking link says so, and shows nothing about the order', (tester) async {
    await pumpScreen(tester, const GuestOrderScreen(shortCode: 'HEAD-45AB-CD12', trackKey: 'bad'), size: _tall,
        overrides: [guestPayApiProvider.overrideWithValue(_fake(_Calls(), badLink: true))]);
    expect(find.byKey(const Key('guest-order-bad')), findsOneWidget);
    expect(find.text('Wireless headphones'), findsNothing);
  });
}
