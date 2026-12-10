import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show AgreementDelivery, DeliveryState, agreementDeliveryProvider;
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_edge_screens.dart';
import 'package:cleer/ui/disputes/widgets/dispute_money_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/deal_money_strip.dart' show dealFirstNames;
import 'package:cleer/ui/disputes/widgets/dispute_screen.dart';
import 'package:cleer/ui/payment_problems/payment_problem_screens.dart' show paymentProblemTime;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

class _Me extends UserProfile {
  @override
  User build() => SampleData.guestUser;
}

class _Delivery extends AgreementDelivery {
  _Delivery(this.value);
  final DeliveryState value;
  @override
  Future<DeliveryState> build(String agreementId) async => value;
}

StatusHistory _step(String to, String by, DateTime at) =>
    StatusHistory(entityId: 'b1', entityType: 'AGREEMENT', context: 'CORE_STATUS', newStatus: to, changedBy: by, createdAt: at);

void main() {
  testWidgets('the courier page says it is the courier’s, warns about fee links, and opens the courier’s address', (tester) async {
    Uri? opened;
    const shipment = Shipment(
        id: 's1', agreementId: 'b1', method: DeliveryMethod.courier, status: ShipmentStatus.inTransit, waybillNumber: '7KQ2-4471',
        trackingUrl: 'https://courier.example/track/7KQ2-4471');
    await pumpScreen(tester, CourierPageScreen(shipment: shipment, courierName: 'GIG', open: (u) async => opened = u));
    expect(find.text('GIG · 7KQ2-4471'), findsOneWidget);
    expect(find.text(tr.inTransit), findsOneWidget);
    expect(find.text(tr.buyCourierNote), findsOneWidget);
    expect(find.byKey(const Key('courier-scam')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('courier-open')));
    await tester.tap(find.byKey(const Key('courier-open')));
    await tester.pump();
    expect(opened.toString(), 'https://courier.example/track/7KQ2-4471');
  });

  test('a late report is offered only after an auto-release, and only for a while', () {
    final now = DateTime(2026, 12, 12, 15);
    final auto = now.subtract(const Duration(minutes: 30));
    expect(recentAutoRelease([_step('READY_FOR_RELEASE', 's7', auto.subtract(const Duration(days: 2))), _step('PROCESSING_RELEASE', 'AUTO_RELEASE', auto)], now), auto.toLocal());
    expect(recentAutoRelease([_step('PROCESSING_RELEASE', 'guest', auto)], now), isNull, reason: 'the buyer released it themselves');
    expect(recentAutoRelease([_step('PROCESSING_RELEASE', 'AUTO_RELEASE', now.subtract(CleerRules.releaseCoolOff))], now), isNull);
  });

  testWidgets('the seller is told not to chase a buyer who has not confirmed, and when the money is paid on its own', (tester) async {
    final now = DateTime(2026, 12, 11, 16, 30);
    final at = DateTime(2026, 12, 12, 14);
    final deal = SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.readyForRelease, releaseEligibleAt: at);
    await pumpScreen(tester, Scaffold(body: SilentBuyerCard(agreement: deal, now: now)));
    expect(find.textContaining(RegExp(r'^Delivered\. \S+ hasn’t confirmed yet$')), findsOneWidget);
    expect(find.text('You don’t have to chase them. If they report nothing by the deadline, you’re paid automatically.'), findsOneWidget);
    expect(find.text('Paid to you automatically in'), findsOneWidget);
    expect(find.text('21h 30m'), findsOneWidget);
    expect(find.text(paymentProblemTime(at)), findsOneWidget);
    expect(find.textContaining('Check your item. If you do nothing, the money is released to Adaeze on ${paymentProblemTime(at)}.'), findsOneWidget);
    // With the delivery known, the line names what proves it arrived (Edge-Del-Silent).
    const door = Shipment(id: 's', agreementId: 'b1', method: DeliveryMethod.rider, status: ShipmentStatus.delivered, kind: DeliveryKind.rider);
    await pumpScreen(tester, Scaffold(body: SilentBuyerCard(agreement: deal, now: now, shipment: door)));
    expect(find.text('${paymentProblemTime(at)} · Proof: the buyer’s code was accepted at the door'), findsOneWidget);
    expect(SilentBuyerCard.proofText(const Shipment(id: 's', agreementId: 'b1', method: DeliveryMethod.courier, status: ShipmentStatus.delivered, kind: DeliveryKind.courierBooked)),
        'Proof: the courier’s delivery record');
    expect(SilentBuyerCard.proofText(const Shipment(id: 's', agreementId: 'b1', method: DeliveryMethod.bus, status: ShipmentStatus.delivered, kind: DeliveryKind.bus)), isNull);
    expect(SilentBuyerCard.leftText(const Duration(minutes: 45)), '45m');
    expect(SilentBuyerCard.leftText(const Duration(seconds: 20)), '1m');
  });

  testWidgets('the card is not shown before delivery, once the time has passed, or for a service', (tester) async {
    final now = DateTime(2026, 12, 11, 16, 30);
    final at = DateTime(2026, 12, 12, 14);
    for (final deal in [
      SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.funded, releaseEligibleAt: at),
      SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.readyForRelease, releaseEligibleAt: now.subtract(const Duration(minutes: 1))),
      SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.readyForRelease),
      SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.readyForRelease, releaseEligibleAt: at, category: AgreementCategory.servicesWork),
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpScreen(tester, Scaffold(body: SilentBuyerCard(agreement: deal, now: now)));
      expect(find.byKey(const Key('silent-buyer')), findsNothing);
    }
  });

  testWidgets('the late report screen says how long a problem can still be reported, and opens the report', (tester) async {
    final at = DateTime(2026, 12, 12, 14);
    final until = at.add(CleerRules.releaseCoolOff - CleerRules.releaseReportCutoff);
    final deal = SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.processingRelease, releaseEligibleAt: at.add(CleerRules.releaseCoolOff));
    await pumpScreen(tester, LateReportScreen(agreement: deal, releasedAt: at, until: until),
        extraRoutes: [GoRoute(path: '/agreements/details/:id/dispute', builder: (_, s) => Text('report ${s.pathParameters['id']}'))]);
    expect(find.text('Your check time ended, so the money was released'), findsOneWidget);
    expect(find.text('You can still tell us about a problem for 2 hours after release. After that Cleer can’t pull the money back, but we still help.'), findsOneWidget);
    expect(find.text(tr.buyLateStrip(naira(450000), 'Adaeze', paymentProblemTime(at))), findsOneWidget);
    expect(find.text('You can still report until'), findsOneWidget);
    expect(find.text(paymentProblemTime(until)), findsOneWidget);
    expect(find.text('A late report asks the seller to put it right. Cleer reviews the evidence, and repeated problems lower a seller’s trust score.'), findsOneWidget);
    expect(find.text('Report a problem now'), findsOneWidget);
    expect(find.text(tr.buyLateFine), findsOneWidget);
  });

  test('a problem can be reported until 10 minutes before the payout, and only in the pause after a release', () {
    final due = DateTime.utc(2026, 12, 12, 15);
    final deal = SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.processingRelease, releaseEligibleAt: due);
    expect(reportDeadline(deal), due.subtract(const Duration(minutes: 10)).toLocal());
    expect(reportDeadline(deal.copyWith(status: AgreementStatus.released)), isNull);
    expect(reportDeadline(deal.copyWith(disbursementType: DisbursementType.milestones)), isNull);
  });

  testWidgets('the preview shows the late report on the released sample deal', (tester) async {
    final deal = SampleData.completedAgreements.firstWhere((a) => a.id == 'a6');
    await pumpScreen(tester, Scaffold(body: LateReportBanner(agreement: deal)), overrides: [guestModeProvider.overrideWith(_GuestOn.new)]);
    expect(find.byKey(const Key('late-report-banner')), findsOneWidget);
  });

  test('a decided dispute divides the item price the way payouts do', () {
    expect(disputeShares('SPLIT', 60, 450000), (270000.0, 180000.0, 60));
    expect(disputeShares('SPLIT', 95, 1000), (900.0, 100.0, 90), reason: 'payouts cap a split at 90%');
    expect(disputeShares('REFUND_BUYER', null, 1000), (0.0, 1000.0, 0));
    expect(disputeShares('RELEASE_TO_SELLER', null, 1000), (1000.0, 0.0, 100));
    expect(disputeShares('SPLIT', null, 1000), isNull);
  });

  testWidgets('both people see the same two amounts, each from their own side', (tester) async {
    final deal = SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.released);
    const d = DisputeCase(id: 'd', agreementId: 'b1', reason: 'not_as_described', status: 'RESOLVED', stage: 'DECIDED', decision: 'SPLIT', splitPercentToSeller: 60);
    await pumpScreen(tester, Scaffold(body: SingleChildScrollView(child: DisputeMoneyCard(dispute: d, agreement: deal, iAmSeller: false))));
    expect(find.text(tr.buyDecidedToSeller('Adaeze', '60')), findsOneWidget);
    expect(find.text(tr.buyDecidedRefundYou('40')), findsOneWidget);
    expect(find.text(naira(270000)), findsOneWidget);
    expect(find.text(naira(180000)), findsOneWidget);

    await pumpScreen(tester, Scaffold(body: SingleChildScrollView(child: DisputeMoneyCard(dispute: d, agreement: deal, iAmSeller: true))));
    expect(find.text(tr.buyDecidedToYou('60')), findsOneWidget);
    expect(find.text(tr.buyDecidedRefundBuyer('Guest', '40')), findsOneWidget);
  });

  testWidgets('the preview opens the split decision on the sample deal', (tester) async {
    await pumpScreen(tester, const DisputeScreen(agreementId: 'a6'), overrides: [
      guestModeProvider.overrideWith(_GuestOn.new),
      userProfileProvider.overrideWith(_Me.new),
    ]);
    expect(find.text(tr.buyDecidedSplitBody), findsOneWidget);
    expect(find.text(tr.buyDecidedToSeller('Bisi', '60'), skipOffstage: false), findsOneWidget);
  });

  testWidgets('a quiet courier: the buyer is told the money stays held, the seller that Cleer is checking', (tester) async {
    final deal = SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.inProgress);
    final at = DateTime(2026, 12, 9, 11);
    await pumpScreen(tester, LostParcelScreen(agreement: deal, isBuyer: true, courierName: 'GIG Logistics', quietAt: at));
    expect(find.text(tr.buyLostBodyBuyer('GIG Logistics', paymentProblemTime(at))), findsOneWidget);
    expect(find.text(tr.buyLostStrip(naira(450000))), findsOneWidget);
    expect(find.text(tr.buyLostStep3), findsOneWidget);
    // Edge-Del-Lost, with the money rule decided for Nigeria: the courier has 72 hours; the buyer is refunded from the
    // held money (the payment fee is kept); the seller is paid by the courier's cover.
    expect(find.text('The courier can’t find your parcel'), findsOneWidget);
    expect(find.text('The courier has 72 hours to find it'), findsOneWidget);
    expect(find.text('Your check window starts again when it arrives.'), findsOneWidget);
    expect(find.text(tr.buyLostRefundBuyer), findsOneWidget);
    expect(find.textContaining('You’ll be paid by the courier’s cover if it isn’t found.'), findsOneWidget);

    await pumpScreen(tester, LostParcelScreen(agreement: deal, isBuyer: false, courierName: 'GIG Logistics', quietAt: at));
    expect(find.text(tr.buyLostBodySeller('GIG Logistics', paymentProblemTime(at))), findsOneWidget);
    expect(find.text('The courier’s cover pays you. Cleer makes the claim for you.'), findsOneWidget);
    expect(find.textContaining('Your money is safe. You’re refunded if it isn’t found.'), findsOneWidget);
  });

  testWidgets('the preview shows the quiet-courier banner on the sample deal', (tester) async {
    final deal = SampleData.ongoingAgreements.firstWhere((a) => a.id == 'a1');
    await pumpScreen(tester, Scaffold(body: DealCourierQuiet(agreement: deal, isBuyer: true)), overrides: [guestModeProvider.overrideWith(_GuestOn.new)]);
    expect(find.byKey(const Key('courier-quiet-banner')), findsOneWidget);
  });

  testWidgets('a refund after the item was sent asks for the item back first, in the preview too', (tester) async {
    await pumpScreen(tester, const DisputeScreen(agreementId: 'a5'), overrides: [
      guestModeProvider.overrideWith(_GuestOn.new),
      userProfileProvider.overrideWith(_Me.new),
    ]);
    expect(find.byKey(const Key('dispute-return')), findsOneWidget);
    expect(find.text(tr.buyReturnHeadBuyer('Kemi')), findsOneWidget);
    expect(find.text(tr.buyReturnStep4, skipOffstage: false), findsOneWidget);
    // Edge-Del-Return, with the rule decided for Nigeria: the seller pays the courier for a wrong or faulty item.
    expect(find.text('Kemi pays the courier for a wrong or faulty item.', skipOffstage: false), findsOneWidget);
    expect(find.text('The courier’s delivery scan confirms it’s back', skipOffstage: false), findsOneWidget);
    expect(find.text('Usually the same day.', skipOffstage: false), findsOneWidget);
    expect(find.text('Book the return', skipOffstage: false), findsOneWidget);
    expect(find.text('Kemi said I can keep it', skipOffstage: false), findsOneWidget);
  });

  testWidgets('the seller of a returned item: who pays the courier, and "It’s back with me" refunds the buyer', (tester) async {
    final deal = SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.disputed);
    final (buyer, _) = dealFirstNames(deal);
    final asked = <String>[];
    const d = DisputeCase(id: 'd', agreementId: 'a', reason: 'not_as_described', status: 'UNDER_REVIEW', stage: 'IN_REVIEW', awaitingReturn: true, returnPayer: 'SELLER');
    await pumpScreen(tester, SingleChildScrollView(child: DisputeReturnCard(agreement: deal, iAmSeller: true, dispute: d, onAction: (a, _) async { asked.add(a); return true; })),
        overrides: [guestModeProvider.overrideWith(_GuestOff.new)]);
    expect(find.text(tr.buyReturnSellerPayNote(48, buyer)), findsOneWidget);
    await tester.tap(find.byKey(const Key('return-its-back')));
    await tester.pumpAndSettle();
    expect(asked, ['itemBack']);

    await tester.pumpWidget(const SizedBox.shrink());
    const byBuyer = DisputeCase(id: 'd', agreementId: 'a', reason: 'CANCEL_NOT_ANSWERED', status: 'UNDER_REVIEW', stage: 'IN_REVIEW', awaitingReturn: true, returnPayer: 'BUYER');
    await pumpScreen(tester, SingleChildScrollView(child: DisputeReturnCard(agreement: deal, iAmSeller: false, dispute: byBuyer, onAction: (a, _) async { asked.add(a); return true; })),
        overrides: [guestModeProvider.overrideWith(_GuestOff.new)]);
    expect(find.text(tr.buyReturnYouPay, skipOffstage: false), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('return-book')));
    await tester.tap(find.byKey(const Key('return-book')));
    await tester.pumpAndSettle();
    expect(asked.last, 'bookReturn');
  });

  testWidgets('Cleer books the return: the seller is asked to pay, the buyer waits, then both see it booked', (tester) async {
    final deal = SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.disputed);
    final (buyer, seller) = dealFirstNames(deal);
    final due = DateTime(2026, 12, 11, 15);
    final waiting = DisputeCase(id: 'd', agreementId: 'a', reason: 'not_as_described', status: 'UNDER_REVIEW', stage: 'IN_REVIEW', awaitingReturn: true,
        returnPayer: 'SELLER', returnState: 'WAITING_FOR_SELLER', returnPrice: 3100, returnPaymentId: 'ret-pay-1', returnPayDueAt: due);
    Future<bool> ok(String a, String _) async => true;
    await pumpScreen(tester, SingleChildScrollView(child: DisputeReturnCard(agreement: deal, iAmSeller: false, dispute: waiting, onAction: ok)),
        overrides: [guestModeProvider.overrideWith(_GuestOff.new)]);
    expect(find.byKey(const Key('return-waiting-seller'), skipOffstage: false), findsOneWidget);
    expect(find.textContaining('Fri 11 Dec', skipOffstage: false), findsOneWidget);
    expect(find.byKey(const Key('return-book'), skipOffstage: false), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpScreen(tester, SingleChildScrollView(child: DisputeReturnCard(agreement: deal, iAmSeller: true, dispute: waiting, onAction: ok)),
        overrides: [guestModeProvider.overrideWith(_GuestOff.new)]);
    // ₦3,100 plus the 10% margin, rounded up to ₦100: ₦3,500. What the courier doesn't need goes back.
    expect(sellerReturnCharge(3100), 3500);
    expect(find.text('Pay ₦3,500 for the return courier', skipOffstage: false), findsOneWidget);
    expect(find.textContaining('or $buyer keeps the item and is refunded', skipOffstage: false), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    final booked = DisputeCase(id: 'd', agreementId: 'a', reason: 'not_as_described', status: 'UNDER_REVIEW', stage: 'IN_REVIEW', awaitingReturn: true, returnPayer: 'SELLER', returnState: 'BOOKED');
    await pumpScreen(tester, SingleChildScrollView(child: DisputeReturnCard(agreement: deal, iAmSeller: false, dispute: booked, onAction: ok)),
        overrides: [guestModeProvider.overrideWith(_GuestOff.new)]);
    expect(find.text('Return courier booked', skipOffstage: false), findsOneWidget);
    expect(find.textContaining('reaches $seller', skipOffstage: false), findsOneWidget);
    expect(find.byKey(const Key('return-said-keep'), skipOffstage: false), findsNothing);
  });

  group('Cash-2-Door: released at the door, as the seller sees it', () {
    final codeAt = DateTime(2026, 12, 12, 9, 53);
    final due = codeAt.add(CleerRules.releaseCoolOff);
    final deal = SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.processingRelease, releaseEligibleAt: due);
    Shipment shipment(DeliveryMethod m) => Shipment(id: 's1', agreementId: deal.id!, method: m, status: ShipmentStatus.delivered, deliveredAt: codeAt);
    Future<void> open(WidgetTester tester, Agreement a, Shipment s, DateTime now) => pumpScreen(tester, Scaffold(body: SingleChildScrollView(child: DoorReleaseCard(agreement: a, now: now))),
        size: const Size(390, 1000), overrides: [agreementDeliveryProvider(deal.id!).overrideWith(() => _Delivery(DeliveryState(shipment: s)))]);

    testWidgets('the money is held for the check, then paid; the buyer can report until shortly before', (tester) async {
      await open(tester, deal, shipment(DeliveryMethod.meetup), codeAt.add(const Duration(minutes: 1)));
      await settle(tester);
      final (buyer, _) = dealFirstNames(deal);
      String t(DateTime d) => TimeOfDay.fromDateTime(d).format(tester.element(find.byType(DoorReleaseCard)));
      final amount = naira(deal.breakdown.sellerReceives);
      expect(find.text(tr.doorTitle), findsOneWidget);
      expect(find.text(tr.doorCodeLine(buyer, t(codeAt))), findsOneWidget);
      expect(find.text(tr.doorHeld(amount, CleerRules.releaseCoolOff.inHours, t(due))), findsOneWidget);
      expect(find.text(tr.doorStepUntil(t(due.subtract(CleerRules.releaseReportCutoff)))), findsOneWidget, reason: 'the report window ends before the payout');
      expect(find.textContaining(tr.doorBuyerLine(amount, t(due.subtract(CleerRules.releaseReportCutoff)))), findsOneWidget);
      await snap(tester, 'door-release');
    });

    testWidgets('once paid it says the money is on its way, with no report window', (tester) async {
      await open(tester, deal.copyWith(status: AgreementStatus.released), shipment(DeliveryMethod.rider), due.add(const Duration(minutes: 5)));
      await settle(tester);
      expect(find.text(tr.doorSent(naira(deal.breakdown.sellerReceives))), findsOneWidget);
      expect(find.textContaining('can still report'), findsNothing);
    });

    testWidgets('not shown for a courier delivery, which has no handover code', (tester) async {
      await open(tester, deal, shipment(DeliveryMethod.courier), codeAt);
      await settle(tester);
      expect(find.byKey(const Key('door-release')), findsNothing);
    });

    testWidgets('not shown before the money is released', (tester) async {
      await open(tester, deal.copyWith(status: AgreementStatus.readyForRelease), shipment(DeliveryMethod.meetup), codeAt);
      await settle(tester);
      expect(find.byKey(const Key('door-release')), findsNothing);
    });
  });
}

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}
