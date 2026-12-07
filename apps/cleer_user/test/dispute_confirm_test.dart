import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/ui/cancel/cancel_widgets.dart';
import 'package:cleer/ui/disputes/widgets/dispute_confirm.dart';
import 'package:cleer/ui/disputes/widgets/dispute_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

Agreement _deal(AgreementStatus status) => Agreement(
  id: 'a1',
  shortCode: 'AAAA-BBBB-CCCC',
  amount: 10000,
  currency: 'NGN',
  description: 'A phone',
  category: AgreementCategory.physicalGoods,
  status: status,
  disbursementType: DisbursementType.oneTime,
  initiatorRole: InitiatorRole.sender,
  participants: const ['buyer', 'seller'],
  senderId: 'buyer',
  recipientId: 'seller',
);

void main() {
  test('accepting an unanswered cancel request always means cancelling, whichever side accepts', () {
    expect(disputeAcceptOutcome(reason: 'CANCEL_NOT_ANSWERED', iAmSeller: false), DisputeAcceptOutcome.agreeCancel);
    expect(disputeAcceptOutcome(reason: 'CANCEL_NOT_ANSWERED', iAmSeller: true), DisputeAcceptOutcome.agreeCancel);
    expect(disputeAcceptOutcome(reason: 'damaged', iAmSeller: true), DisputeAcceptOutcome.refundBuyer);
    expect(disputeAcceptOutcome(reason: 'buyer_unresponsive', iAmSeller: false), DisputeAcceptOutcome.releaseToSeller);
  });

  test('accepting is not offered until it is known which side I am', () {
    expect(disputeIAmSeller(myId: 'seller', sellerId: null, buyerId: null), isNull, reason: 'deal not loaded yet');
    expect(disputeIAmSeller(myId: null, sellerId: 'seller', buyerId: 'buyer'), isNull, reason: 'profile not loaded yet');
    expect(disputeIAmSeller(myId: null, sellerId: null, buyerId: null), isNull);
    expect(disputeIAmSeller(myId: 'seller', sellerId: 'seller', buyerId: 'buyer'), isTrue);
    expect(disputeIAmSeller(myId: 'buyer', sellerId: 'seller', buyerId: 'buyer'), isFalse);
  });

  test('a reason is never shown as a raw code', () {
    expect(disputeReasonLabel('CANCEL_NOT_ANSWERED'), 'Cancel request not answered');
    expect(disputeReasonLabel('SOME_NEW_REASON'), 'A problem was reported');
    expect(disputeReasonLabel('damaged'), isNot('damaged'));
  });

  test('the case carries what the other side wrote', () {
    final d = DisputeCase.fromJson({'id': 'd', 'agreementId': 'a', 'reason': 'damaged', 'description': 'The screen arrived cracked.'});
    expect(d.description, 'The screen arrived cracked.');
  });

  testWidgets('backing out of the confirmation sends nothing; only the named button continues', (tester) async {
    final results = <String?>[];
    await pumpScreen(tester, Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () async => results.add(await confirmDisputeStep(context, title: 'Accept and refund the buyer?', body: 'This cannot be undone.', cta: 'Accept & refund', dismiss: 'Cancel', withNote: true)),
      child: const Text('open'),
    ))));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('This cannot be undone.'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5)); // outside the dialog
    await tester.pumpAndSettle();
    expect(results, [null]);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(results, [null, null]);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Accept & refund'));
    await tester.pumpAndSettle();
    expect(results, [null, null, '']);
  });

  test('the refund tile prefers money that moved over a refused try and adds part-refunds up', () {
    expect(RefundSummary.of(const []), isNull);
    final retried = RefundSummary.of([
      {'amount': 10000, 'status': 'SUCCESSFUL', 'createdAt': '2026-11-03T10:00:00Z', 'feeRefunded': true},
      {'amount': 10000, 'status': 'FAILED', 'createdAt': '2026-11-02T10:00:00Z'},
    ])!;
    expect(retried.status, 'SUCCESSFUL');
    expect(retried.amount, 10000);
    expect(retried.feeRefunded, isTrue);
    final failedLater = RefundSummary.of([
      {'amount': 10000, 'status': 'SUCCESSFUL', 'createdAt': '2026-11-02T10:00:00Z'},
      {'amount': 10000, 'status': 'FAILED', 'createdAt': '2026-11-03T10:00:00Z'},
    ])!;
    expect(failedLater.status, 'SUCCESSFUL');
    final parts = RefundSummary.of([
      {'amount': 4000, 'status': 'SUCCESSFUL', 'createdAt': '2026-11-02T10:00:00Z'},
      {'amount': 6000, 'status': 'PENDING', 'createdAt': '2026-11-03T10:00:00Z'},
    ])!;
    expect(parts.amount, 10000);
    expect(parts.status, 'PENDING');
    final onlyFailed = RefundSummary.of([
      {'amount': 10000, 'status': 'FAILED', 'createdAt': '2026-11-02T10:00:00Z'},
    ])!;
    expect(onlyFailed.status, 'FAILED');
    expect(onlyFailed.amount, 10000);
  });

  testWidgets('the cancel sheet explains a disputed deal instead of showing nothing', (tester) async {
    final deal = _deal(AgreementStatus.disputed);
    await pumpScreen(tester, Scaffold(body: AgreementCancelSection(agreement: deal, inSheet: true)), overrides: [
      cancelOptionsProvider('a1').overrideWith((ref) async => CancelOptions({'status': 'DISPUTED', 'isBuyer': true})),
    ]);
    expect(find.text('This deal is in dispute'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Open the dispute'), findsOneWidget);
  });

  testWidgets('cancel options that fail to load say so and can be retried', (tester) async {
    var offline = true;
    final deal = _deal(AgreementStatus.funded);
    await pumpScreen(tester, Scaffold(body: AgreementCancelSection(agreement: deal)), overrides: [
      cancelOptionsProvider('a1').overrideWith((ref) async {
        if (offline) throw Exception('offline');
        return CancelOptions({'status': 'FUNDED', 'isBuyer': true, 'canRequest': true});
      }),
    ]);
    expect(find.textContaining('We couldn’t load the cancel options'), findsOneWidget);
    offline = false;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.textContaining('We couldn’t load the cancel options'), findsNothing);
    expect(find.text('Ask to cancel'), findsOneWidget);
  });
}
