import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/bring/bring_screens.dart';
import 'package:cleer/ui/business/widgets/business_tools_screen.dart';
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
    await _tap(tester, find.text('Bring your customers'));
    expect(find.byKey(const Key('bring-progress')), findsOneWidget);
  });
}
