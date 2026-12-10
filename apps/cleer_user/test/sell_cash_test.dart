import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/business/widgets/business_tools_screen.dart';
import 'package:cleer/ui/get_paid/get_paid_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

final _guest = [guestModeProvider.overrideWith(_GuestOn.new)];
const _tall = Size(390, 2200);

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await settle(tester);
}

void main() {
  testWidgets('Cash-1 lets a seller pick how they are paid and says which ways are not open yet', (tester) async {
    await pumpScreen(tester, const PaidWhenScreen(), size: _tall, overrides: _guest);
    expect(find.text('When do you want to be paid?'), findsOneWidget);
    expect(find.text('After the buyer checks it'), findsOneWidget);
    expect(find.text('Not yet'), findsNWidgets(2));
    expect(find.byKey(const Key('paid-not-yet')), findsNothing);
    await _tap(tester, find.byKey(const Key('paid-atDoor')));
    expect(find.byKey(const Key('paid-not-yet')), findsOneWidget);
    await _tap(tester, find.byKey(const Key('paid-stages')));
    expect(find.byKey(const Key('paid-not-yet')), findsNothing);
    expect(find.text('Start a deal this way'), findsOneWidget);
  });

  testWidgets('Cash-3 shows the seller’s standing and the split of a deal', (tester) async {
    await pumpScreen(tester, const EarlyPayoutScreen(), size: _tall, overrides: _guest);
    expect(find.byKey(const Key('early-standing')), findsOneWidget);
    expect(find.text('You qualify for early payout'), findsOneWidget);
    expect(find.byKey(const Key('early-split')), findsOneWidget);
    expect(find.text('₦225,000'), findsNWidgets(2));
    expect(find.byKey(const Key('early-not-yet')), findsOneWidget);
  });

  testWidgets('Cash-4 lists money coming by day with the 7-day total', (tester) async {
    await pumpScreen(tester, const MoneyComingScreen(), size: _tall, overrides: _guest);
    expect(find.byKey(const Key('coming-total')), findsOneWidget);
    expect(find.text('₦842,500'), findsOneWidget);
    expect(find.text('from 5 deals'), findsOneWidget);
    expect(find.byKey(const Key('coming-g1-180000')), findsOneWidget);
    expect(find.text('Cake for Amaka · Deposit'), findsOneWidget);
    expect(find.byKey(const Key('coming-empty')), findsNothing);
  });

  testWidgets('Edge-Payout-Failed explains what happened and offers another account', (tester) async {
    await pumpScreen(tester, const PayoutFailedScreen(agreementId: 'guest-deal'), size: _tall, overrides: _guest);
    expect(find.byKey(const Key('payout-failed')), findsOneWidget);
    expect(find.text('Account restricted'), findsOneWidget);
    // The board's words: who refused it, that the money is still held and hasn't gone back to the buyer.
    expect(find.text('We couldn’t pay your bank'), findsOneWidget);
    expect(find.textContaining('Zenith Bank ••••7730 rejected the transfer of'), findsOneWidget);
    expect(find.textContaining('It has not gone back to the buyer.'), findsOneWidget);
    expect(find.text('Reason from the bank'), findsOneWidget);
    expect(find.text('Payouts only go to an account in your verified name: TUNDE ADEYEMI.'), findsOneWidget);
    expect(find.text('Use another bank account'), findsOneWidget);
    expect(find.text('Try this account again'), findsOneWidget);
    expect(find.text('We’ll try again'), findsOneWidget);
    expect(find.textContaining('Automatically, ').evaluate().isNotEmpty || find.text(tr.sellPayoutWaitingForYou).evaluate().isNotEmpty, isTrue);
  });

  testWidgets('the payout banner shows on a deal page and opens the full screen', (tester) async {
    await pumpScreen(tester, const Scaffold(body: PayoutFailedBanner(agreementId: 'guest-deal')), overrides: _guest);
    expect(find.byKey(const Key('deal-payout-failed')), findsOneWidget);
    await _tap(tester, find.text('See what happened'));
    expect(find.byKey(const Key('payout-failed')), findsOneWidget);
  });

  testWidgets('the Business tools hub opens Getting paid', (tester) async {
    await pumpScreen(tester, const BusinessToolsScreen(), size: _tall, overrides: _guest);
    final tile = find.text('Getting paid');
    expect(tile, findsOneWidget);
    await _tap(tester, tile);
    expect(find.text('When do you want to be paid?'), findsOneWidget);
  });
}
