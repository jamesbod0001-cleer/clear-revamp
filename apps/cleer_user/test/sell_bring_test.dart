import 'package:cleer/domain/providers/bring/bring_provider.dart';
import 'dart:async';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/ui/bring/bring_screens.dart';
import 'package:cleer/ui/business/widgets/business_tools_screen.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations_yo.dart' as yo;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

final _guest = [guestModeProvider.overrideWith(_GuestOn.new)];
const _tall = Size(390, 2400);

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await settle(tester);
}

void main() {
  testWidgets('Bring-1 shows new buyers so far, what is earned, and says rewards are not switched on yet', (tester) async {
    await pumpScreen(tester, const BringRewardsScreen(), size: _tall, overrides: _guest);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('3 more and your next 10 sales have no Cleer fee'), findsOneWidget);
    expect(find.text('7 of 10 new buyers'), findsOneWidget);
    expect(find.byKey(const Key('bring-not-yet')), findsOneWidget);
    expect(find.text('Every 10 new buyers'), findsOneWidget);
    expect(find.text('10 fee-free sales + a Top seller ribbon'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('bring-results')));
    expect(find.byKey(const Key('bring-counts')), findsOneWidget);
  });

  testWidgets('Bring-2 picks customers, leaves out someone told recently, and prepares one message each', (tester) async {
    await pumpScreen(tester, const BringTellScreen(), size: _tall, overrides: _guest);
    expect(find.text('Amaka'), findsOneWidget);
    expect(find.text('Ordered 3 times'), findsOneWidget);
    expect(find.text('Started an order, didn’t pay'), findsOneWidget);
    expect(find.text('Told 2 days ago'), findsOneWidget);
    expect(find.text('Pick who to tell'), findsWidgets);
    expect(find.textContaining('Cleer never messages your contacts itself'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('bring-all')));
    expect(find.text('All selected'), findsOneWidget);
    expect(find.text('Send to 3 customers on WhatsApp'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('bring-c-c2')));
    expect(find.text('Send to 2 customers on WhatsApp'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('bring-send')));
    expect(find.text('2 messages ready'), findsOneWidget);
    expect(find.text('Open WhatsApp'), findsNWidgets(2));
    await _tap(tester, find.text('Open WhatsApp').first);
    expect(find.text('In Look around nothing is sent. Sign up to tell your customers.'), findsOneWidget);
    expect(find.text('Opened'), findsOneWidget);
  });

  testWidgets('Bring-2 puts the message in Yorùbá and adds someone from the phone’s contacts, whose own chat opens', (tester) async {
    await pumpScreen(tester, const BringTellScreen(), size: _tall, overrides: [
      ..._guest,
      pickPhoneContactProvider.overrideWithValue(() async => const PhoneContact(ref: 'k1', name: 'Kemi Bello', whatsApp: '2348031234567')),
      // Yorùbá is loaded from its own file in the app; here it is used directly.
      messageLanguageLoaderProvider.overrideWithValue((_) async => yo.AppLocalizationsYo()),
    ]);
    expect(find.text('YOUR MESSAGE'), findsOneWidget);
    expect(find.textContaining('You can now order and pay me safely with Cleer'), findsOneWidget);
    expect(find.textContaining('[my link]'), findsOneWidget);
    expect(find.text('In Yorùbá'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('bring-language')));
    await _tap(tester, find.byKey(const Key('bring-lang-yo')));
    expect(find.textContaining('Ẹ n lẹ́ o!'), findsOneWidget);
    expect(find.textContaining('pẹ̀lú Cleer'), findsOneWidget);

    await _tap(tester, find.byKey(const Key('bring-edit')));
    expect(find.byKey(const Key('bring-message')), findsOneWidget);
    expect(find.text('Your shop link is added to the end for each customer.'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('bring-edit')));

    await _tap(tester, find.byKey(const Key('bring-contacts')));
    expect(find.text('Kemi Bello'), findsOneWidget);
    expect(find.text('In your contacts'), findsOneWidget);
    expect(find.text('Send to 1 customer on WhatsApp'), findsOneWidget, reason: 'someone added from contacts is ticked');
    await _tap(tester, find.byKey(const Key('bring-send')));
    expect(find.text('1 message ready'), findsOneWidget);
    expect(find.text('Kemi'), findsOneWidget);
  });

  test('a phone-book number becomes a WhatsApp number, at home and abroad', () {
    expect(whatsAppNumber('0803 123 4567', regionIso: 'NG'), '2348031234567');
    expect(whatsAppNumber('+44 7700 900123', regionIso: 'NG'), '447700900123');
    expect(whatsAppNumber('07700 900123', regionIso: 'GB'), '447700900123');
    expect(whatsAppNumber('0044 7700 900123'), '447700900123');
    expect(whatsAppNumber('2348031234567', regionIso: 'NG'), '2348031234567');
    expect(whatsAppNumber('(212) 555-0142', regionIso: 'US'), '12125550142');
    expect(whatsAppNumber('0803 123 4567', regionIso: 'XX'), '2348031234567', reason: 'an unknown region is taken as Nigeria');
    expect(whatsAppNumber('call me'), isNull);
  });

  testWidgets('Bring-2 names the shop in the message even when the shop loads after the page opens', (tester) async {
    final shop = Completer<Storefront?>();
    await pumpScreen(tester, const BringTellScreen(), size: _tall, overrides: [..._guest, myStorefrontProvider.overrideWith((ref) => shop.future)]);
    expect(find.textContaining('Hello! It’s .'), findsOneWidget, reason: 'nothing to name yet');
    shop.complete(const Storefront(id: 's', ownerId: 'o', handle: 'zada', name: 'Zada', status: 'LIVE'));
    await settle(tester);
    expect(find.textContaining('Hello! It’s Zada.'), findsOneWidget);
    expect(find.textContaining('Hello! It’s .'), findsNothing);
  });

  testWidgets('Bring-3 previews the message the customer gets', (tester) async {
    await pumpScreen(tester, const BringMessagePreviewScreen(storeName: 'Bimbo’s Bakes', message: 'Hello! Order safely with Cleer.'), overrides: _guest);
    expect(find.byKey(const Key('bring-bubble')), findsOneWidget);
    expect(find.text('Hello! Order safely with Cleer.'), findsOneWidget);
    expect(find.text('Pay safely with Cleer'), findsOneWidget);
    expect(find.text('It comes from someone they already know, which is why they open it.'), findsOneWidget);
  });

  testWidgets('Bring-4 shows told, opened and paid, with new and returning buyers and one nudge', (tester) async {
    await pumpScreen(tester, const BringResultsScreen(), size: _tall, overrides: _guest);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('Amaka paid ₦22,500'), findsOneWidget);
    expect(find.text('New buyer'), findsOneWidget);
    expect(find.text('Returning'), findsOneWidget);
    expect(find.text('Ngozi opened your shop'), findsOneWidget);
    expect(find.byKey(const Key('bring-nudge-b3')), findsOneWidget);
    expect(find.byKey(const Key('bring-nudge-b4')), findsNothing, reason: 'only someone who opened it gets a nudge button');
    expect(find.text('Kemi hasn’t opened it'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('bring-nudge-b3')));
    expect(find.text('In Look around nothing is sent. Sign up to tell your customers.'), findsOneWidget);
  });

  testWidgets('the Business tools hub opens Bring your customers', (tester) async {
    await pumpScreen(tester, const BusinessToolsScreen(), size: _tall, overrides: _guest);
    await openAllTools(tester);
    await _tap(tester, find.text('Bring your customers'));
    expect(find.byKey(const Key('bring-progress')), findsOneWidget);
  });
}
