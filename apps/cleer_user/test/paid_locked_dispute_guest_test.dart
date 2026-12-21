import 'package:cleer/domain/providers/guest_pay/guest_pay_provider.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/paid_locked_card.dart';
import 'package:cleer/ui/core/widgets/refuse_delivery_note.dart';
import 'package:cleer/ui/disputes/widgets/dispute_complaint_pack.dart';
import 'package:cleer/ui/disputes/widgets/dispute_progress.dart';
import 'package:cleer/ui/payment_links/guest/guest_checkout_screens.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/data/policies.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'screenshots/harness.dart';

const _tall = Size(390, 2000);
const _seller = LinkSeller(name: 'Tunde Bakare', verified: true, business: 'Tunde Gadgets');
const _link = PaymentLink(id: 'l1', title: 'Wireless headphones', slug: 'headphones', handle: 'tunde', amount: 25000, seller: _seller);
const _buyer = User(id: 'b1', identityId: 'b1', phoneNumber: '+2348031234417', firstName: 'Ngozi', lastName: 'Okafor', flutterwaveCustomerId: '');
const _sellerUser = User(id: 's1', identityId: 's1', phoneNumber: '+2348035551009', firstName: 'Tunde', lastName: 'Bakare', flutterwaveCustomerId: '');

Agreement _deal({AgreementStatus status = AgreementStatus.funded}) => Agreement(
      id: 'd1', shortCode: 'ABCD-EFGH-JKLM', amount: 52000, deliveryFee: 2000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.physicalGoods, description: 'Lace gown', initiatorRole: InitiatorRole.recipient, status: status,
      sender: _buyer, recipient: _sellerUser, senderId: 'b1', recipientId: 's1', senderName: 'Ngozi Okafor', recipientName: 'Tunde Bakare', participants: const ['b1', 's1'],
    );

void main() {
  group('A · guest checkout (still switched off)', () {
    test('guest pay stays off', () => expect(CleerRules.guestPayOn, isFalse));

    testWidgets('who asks, the breakdown, the price lock with Report, and when the seller is paid', (tester) async {
      await pumpScreen(tester, const GuestCheckoutScreen(link: _link), size: _tall,
          extraRoutes: [GoRoute(path: '/check', builder: (_, _) => const Scaffold(body: Text('checker')))]);
      expect(find.text('Tunde Gadgets is asking you to pay'), findsOneWidget);
      expect(find.text('Item price'), findsOneWidget);
      expect(find.text('Cleer protection'), findsOneWidget);
      expect(find.text('You pay'), findsOneWidget);
      expect(find.text('Price locked when you pay'), findsOneWidget);
      expect(find.text('If anyone asks for an extra ‘dispatch’ or ‘clearance’ fee later, don’t pay. Report it here.'), findsOneWidget);
      expect(find.text('Tunde Gadgets gets paid only when you confirm the item arrived as described.'), findsOneWidget);
      expect(find.byKey(const Key('refuse-delivery-note')), findsNothing, reason: 'no delivery chosen, so no delivery fee to talk about');
      await tester.ensureVisible(find.byKey(const Key('guest-report')));
      await tester.tap(find.byKey(const Key('guest-report')));
      await settle(tester);
      expect(find.text('checker'), findsOneWidget, reason: 'Report opens the existing scam check and report flow');
    });

    test('rider prices carry the two areas; the deal says who carries the fee', () async {
      final api = GuestPayApi((kind, _) async => switch (kind) {
            'guestQuote' => {'quotes': [{'providerName': 'Kwik', 'price': 2000, 'quoteToken': 't'}], 'fromArea': 'Lagos', 'toArea': 'Ogun'},
            'guestCreateDeal' => {'id': 'a1', 'shortCode': 'X', 'total': 27000, 'feeBearer': 'SPLIT'},
            _ => {},
          });
      final q = await api.quoteWithAreas('s', linkId: 'l1', address: const {});
      expect((q.from, q.to, q.riders.single.price), ('Lagos', 'Ogun', 2000.0));
      expect((await api.createDeal('s', linkId: 'l1', address: const {}, channel: 'link')).feeBearer, 'SPLIT');
    });

    testWidgets('the refusal rule is said before paying whenever there is a delivery fee', (tester) async {
      await pumpScreen(tester, const Scaffold(body: Column(children: [RefuseDeliveryNote(fee: 2500), RefuseDeliveryNote(fee: 0)])));
      expect(find.text('If you refuse delivery without a good reason, the ₦2,500 delivery fee goes to the seller. If the item is wrong, damaged or very late, you get everything back.'), findsOneWidget);
      expect(find.byKey(const Key('refuse-delivery-note')), findsOneWidget, reason: 'nothing to say without a fee');
    });
  });

  group('B · seller “Paid & locked”', () {
    final funded = DateTime(2026, 12, 20, 14, 5);
    const address = {'name': 'Ngozi Okafor', 'address': '14 Adeniyi Jones Ave', 'state': 'Lagos', 'landmark': 'blue gate', 'phone': '+2348031234417'};

    test('shows for the seller of a paid goods deal with nothing sent', () {
      final d = DeliveryState(fundedAt: funded);
      expect(showsPaidLocked(_deal(), isSeller: true, delivery: d), isTrue);
      expect(showsPaidLocked(_deal(), isSeller: false, delivery: d), isFalse);
      expect(showsPaidLocked(_deal(status: AgreementStatus.inProgress), isSeller: true, delivery: d), isFalse);
      expect(showsPaidLocked(_deal(), isSeller: true, delivery: DeliveryState(shipment: SampleData.shipment('d1'))), isFalse);
      expect(showsPaidLocked(_deal(), isSeller: true, delivery: null), isFalse);
    });

    test('masks the number', () {
      expect(maskNigerianPhone('+2348031234417'), '0803 *** 4417');
      expect(maskNigerianPhone('08031234417'), '0803 *** 4417');
      expect(maskNigerianPhone('12345'), isNull);
    });

    testWidgets('confirmed time, amount, the warning, the address with landmark, checked number and Book rider', (tester) async {
      var shipped = 0;
      await pumpScreen(tester, Scaffold(body: ListView(children: [
        PaidLockedCard(agreement: _deal(), delivery: DeliveryState(fundedAt: funded, buyerAddress: address, buyerPhoneChecked: true), onShip: () => shipped++),
      ])), size: _tall);
      expect(find.text('Paid & locked'), findsOneWidget);
      expect(find.text('Confirmed by Cleer · 20 Dec, 2:05 PM'), findsOneWidget);
      expect(find.text('₦52,000'), findsOneWidget);
      expect(find.text('This money is really there. Ignore screenshots and SMS alerts; only this screen counts.'), findsOneWidget);
      expect(find.textContaining('14 Adeniyi Jones Ave'), findsOneWidget);
      expect(find.text('Landmark: blue gate'), findsOneWidget);
      expect(find.text('0803 *** 4417 · number checked'), findsOneWidget);
      expect(find.byKey(const Key('paid-locked-refuse-slot')), findsOneWidget, reason: 'reserved for the delivery builder');
      await tester.tap(find.text('Book rider & ship'));
      expect(shipped, 1);
    });

    testWidgets('an unchecked number is not shown; without the address only the area', (tester) async {
      await pumpScreen(tester, Scaffold(body: ListView(children: [
        PaidLockedCard(agreement: _deal(), delivery: DeliveryState(fundedAt: funded, buyerAddress: address), onShip: () {}),
        PaidLockedCard(agreement: _deal(), delivery: const DeliveryState(deliveryArea: 'Lagos'), onShip: () {}),
      ])), size: _tall);
      expect(find.textContaining('number checked'), findsNothing);
      expect(find.text('Going to Lagos. Cleer gives the courier the full address.'), findsOneWidget);
    });
  });

  group('C · disputes', () {
    final opened = DateTime(2026, 12, 20, 9, 0);
    DisputeCase dispute({String stage = 'AWAITING_RESPONSE', String status = 'OPEN'}) => DisputeCase(
          id: 'x1', agreementId: 'd1', reason: 'not_as_described', status: status, stage: stage, raisedById: 'b1', respondentId: 's1',
          description: 'The gown is a different colour from the photo.', openedAt: opened, respondBy: opened.add(const Duration(hours: 48)));
    final video = DisputeEvidenceItem(id: 'e1', side: 'BUYER', kind: 'VIDEO', key: 'disputes/d1/unboxing.mp4', createdAt: opened.add(const Duration(minutes: 5)));

    test('one decision window, the same as the policy and the server', () {
      expect(CleerRules.disputeDecision, const Duration(hours: 72));
      expect(dispute().decisionBy, opened.add(CleerRules.disputeDecision));
      expect(policies['dispute']!.summary, contains('${CleerRules.disputeDecision.inHours}h'));
      expect(disputeHoursLeft(opened.add(const Duration(hours: 72)), opened.add(const Duration(hours: 30, minutes: 10))), 42);
      expect(disputeHoursLeft(opened, opened.add(const Duration(hours: 1))), 0);
    });

    testWidgets('decision time, hours left with the locked amount, and the reviewer as first name + initial', (tester) async {
      await pumpScreen(tester, Scaffold(body: ListView(children: [
        DisputeDecisionCard(dispute: dispute(), reviewerName: 'Funmi A.', lockedAmount: 52000, now: opened.add(const Duration(hours: 30))),
        DisputeDecisionCard(dispute: dispute(), lockedAmount: 52000, now: opened),
      ])));
      expect(find.text('Decision by Wed 23 Dec, 9:00 AM'), findsNWidgets(2));
      expect(find.text('42 of 72 hours left · ₦52,000 stays locked until then'), findsOneWidget);
      expect(find.text('Funmi A. is reviewing · Cleer disputes team · a real person'), findsOneWidget);
      expect(find.text('Waiting for a reviewer'), findsOneWidget);
    });

    testWidgets('timeline: the report, the unboxing video, the reply awaited, the decision', (tester) async {
      await pumpScreen(tester, Scaffold(body: ListView(children: [
        DisputeTimeline(dispute: dispute(), evidence: [video], reasonLabel: 'Not as described', raisedByMe: true, iAmRespondent: false, otherName: 'Tunde'),
      ])));
      expect(find.text('You reported: Not as described'), findsOneWidget);
      expect(find.text('Unboxing video received · timestamped'), findsOneWidget);
      expect(find.text('Waiting for Tunde’s reply — has until Tue 22 Dec, 9:00 AM'), findsOneWidget);
      expect(find.text('Decision & payout or refund'), findsOneWidget);
    });

    test('complaint pack: only the two parties, with the summary, timeline, both statements and the evidence files', () {
      expect(complaintPackAllowed(_deal(), 'b1'), isTrue);
      expect(complaintPackAllowed(_deal(), 's1'), isTrue);
      expect(complaintPackAllowed(_deal(), 'someone'), isFalse);
      expect(complaintPackAllowed(_deal(), null), isFalse);
      final reply = DisputeMessageItem(id: 'm1', senderId: 's1', senderRole: 'SELLER', body: 'It is the same gown, the light changed the colour.', createdAt: opened.add(const Duration(hours: 3)));
      final sections = complaintPackSections(agreement: _deal(), dispute: dispute(), evidence: [video], messages: [reply], reasonLabel: 'Not as described', buyerName: 'Ngozi Okafor', sellerName: 'Tunde Bakare');
      expect(sections.map((s) => s.$1), ['Deal summary', 'Timeline', 'Statements', 'Evidence files']);
      final text = sections.expand((s) => s.$2).map((r) => '${r.$1} | ${r.$2}').join('\n');
      expect(text, contains('ABCD-EFGH-JKLM'));
      expect(text, contains('The gown is a different colour from the photo.'));
      expect(text, contains('It is the same gown, the light changed the colour.'));
      expect(text, contains('unboxing.mp4'));
      expect(text, contains('20 Dec 2026, 9:05 AM'), reason: 'evidence carries its time');
    });
  });
}
