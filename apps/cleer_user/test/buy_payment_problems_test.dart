import 'package:cleer/domain/policies/payment_issue.dart';
import 'package:cleer/domain/providers/guest/sample_buy.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/deal_money_strip.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_problems/pay_help_screens.dart';
import 'package:cleer/ui/payment_problems/payment_problem_screens.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _Me extends UserProfile {
  @override
  User build() => const User(id: 'guest', identityId: 'guest', phoneNumber: '+2348030000000', firstName: 'Tunde', lastName: 'Adeyemi', flutterwaveCustomerId: '');
}

class _Growth extends Fake implements GrowthRepository {
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    final answer = payload['answer'];
    return Success({
      'found': true, 'kind': 'NAME_CHECK', 'viewer': 'BUYER', 'state': answer == 'UNKNOWN' ? 'REFUNDING' : 'RESOLVED', 'received': 340000,
      'needed': 340000, 'difference': 0, 'at': '2026-12-08T10:00:00Z', 'answer': answer,
    });
  }
}

Agreement _deal(AgreementStatus status) => SampleBuy.underpaidDeal.copyWith(status: status);

void main() {
  group('Where the money is', () {
    testWidgets('each stage puts the money with the right person and says what the other side sees', (tester) async {
      await pumpScreen(tester, const SizedBox());
      final unpaid = dealMoneyCopy(_deal(AgreementStatus.awaitingRecipient), isBuyer: true);
      expect(unpaid.at, MoneyAt.buyer);
      expect(unpaid.line, tr.buyLineUnpaidBuyer);
      // The buyer created the deal, so the seller is the one with the Accept button.
      expect(unpaid.mirror, tr.buyMirrorWithButton('Adaeze', tr.buySeesPayingYou('Guest', naira(450000)), tr.buyBtnAccept));

      final held = dealMoneyCopy(_deal(AgreementStatus.funded), isBuyer: false);
      expect(held.at, MoneyAt.cleer);
      expect(held.line, tr.buyLineHeldSeller(naira(450000), 'Guest'));
      expect(held.mirror, tr.buyMirror('Guest', tr.buySeesPaidHeldBuyer(naira(450000))));

      final travelling = dealMoneyCopy(_deal(AgreementStatus.inProgress), isBuyer: true,
          shipment: const Shipment(id: 's', agreementId: 'b1', method: DeliveryMethod.courier, status: ShipmentStatus.inTransit));
      expect(travelling.line, tr.buyLineTravelBuyer(naira(450000)));

      final delivered = dealMoneyCopy(_deal(AgreementStatus.inProgress), isBuyer: false,
          shipment: const Shipment(id: 's', agreementId: 'b1', method: DeliveryMethod.courier, status: ShipmentStatus.delivered));
      expect(delivered.line, tr.buyLineCheckSeller(naira(450000), 'Guest'), reason: 'delivered goes to the check before the status catches up');
      expect(delivered.mirror, contains(tr.buyBtnCheckRelease));

      expect(dealMoneyCopy(_deal(AgreementStatus.processingRelease), isBuyer: true).at, MoneyAt.seller);
      expect(dealMoneyCopy(_deal(AgreementStatus.cancelled), isBuyer: true, paid: 450000).line, tr.buyLineRefunded);
      expect(dealMoneyCopy(_deal(AgreementStatus.cancelled), isBuyer: true).line, tr.buyLineEndedUnpaid);
    });

    testWidgets('RWA-Everyone: while a rider carries it, the money waits for the buyer’s code; both see the same steps', (tester) async {
      await pumpScreen(tester, const SizedBox());
      const rider = Shipment(id: 's', agreementId: 'b1', method: DeliveryMethod.rider, status: ShipmentStatus.outForDelivery, kind: DeliveryKind.rider);
      final buyer = dealMoneyCopy(_deal(AgreementStatus.inProgress), isBuyer: true, shipment: rider);
      expect(buyer.at, MoneyAt.cleer);
      expect(buyer.line, tr.buyLineRiderBuyer(naira(450000)));
      expect(buyer.mirror, tr.buySeesSameTimeline('Adaeze'));
      expect(dealMoneyCopy(_deal(AgreementStatus.inProgress), isBuyer: false, shipment: rider).line, tr.buyLineRiderSeller(naira(450000), 'Guest'));
      // A courier on the way keeps its own line.
      const courier = Shipment(id: 's', agreementId: 'b1', method: DeliveryMethod.courier, status: ShipmentStatus.inTransit, kind: DeliveryKind.courierBooked);
      expect(dealMoneyCopy(_deal(AgreementStatus.inProgress), isBuyer: true, shipment: courier).line, tr.buyLineTravelBuyer(naira(450000)));
    });

    testWidgets('Edge-Cancel-Asked and Edge-Cancel-Check: the money stays held while a cancel waits', (tester) async {
      await pumpScreen(tester, const SizedBox());
      final now = DateTime(2026, 12, 8, 20, 15), by = DateTime(2026, 12, 9, 14, 15); // 18 hours to reply
      // The seller was asked: the money stays held until they reply or Cleer decides; the buyer sees the hours left.
      final asked = dealMoneyCopy(_deal(AgreementStatus.funded), isBuyer: false, now: now, cancel: (status: 'PENDING', byMe: false, respondBy: by));
      expect(asked.at, MoneyAt.cleer);
      expect(asked.line, tr.buyLineCancelAskedOfMe(naira(450000)));
      expect(asked.mirror, tr.buyMirror('Guest', tr.buySeesCancelAskedByThem(18)));
      // The buyer who asked: held until the seller replies; the seller sees when to reply by.
      final mine = dealMoneyCopy(_deal(AgreementStatus.funded), isBuyer: true, now: now, cancel: (status: 'PENDING', byMe: true, respondBy: by));
      expect(mine.line, tr.buyLineCancelAskedByMe(naira(450000), 'Adaeze'));
      expect(mine.mirror, contains('Wed 9 Dec, 2:15 PM'));
      // Both agreed and Cleer is checking: it goes back to the buyer once the check passes; nobody has to act.
      final check = dealMoneyCopy(_deal(AgreementStatus.inProgress), isBuyer: true, cancel: (status: 'REVIEW', byMe: true, respondBy: null));
      expect(check.line, tr.buyLineCancelCheckBuyer(naira(450000)));
      expect(check.mirror, tr.buySeesSameNothingToDo('Adaeze'));
      expect(dealMoneyCopy(_deal(AgreementStatus.inProgress), isBuyer: false, cancel: (status: 'REVIEW', byMe: false, respondBy: null)).line,
          tr.buyLineCancelCheckSeller(naira(450000), 'Guest'));
      // A declined or withdrawn request, or one on an unpaid deal, leaves the usual line.
      expect(dealMoneyCopy(_deal(AgreementStatus.funded), isBuyer: false, cancel: (status: 'DECLINED', byMe: false, respondBy: null)).line,
          tr.buyLineHeldSeller(naira(450000), 'Guest'));
      expect(dealMoneyCopy(_deal(AgreementStatus.awaitingFunding), isBuyer: true, cancel: (status: 'PENDING', byMe: true, respondBy: by)).at, MoneyAt.buyer);
    });

    testWidgets('the strip names the viewer as "you"', (tester) async {
      await pumpScreen(tester, MoneyStrip(at: MoneyAt.cleer, line: 'held line', buyerName: 'Tunde', sellerName: 'Adaeze', isBuyer: true));
      expect(find.text(tr.buyMoneyTitle), findsOneWidget);
      expect(find.text(tr.buyMoneyYou('Tunde')), findsOneWidget);
      expect(find.text('Adaeze'), findsOneWidget);
      expect(find.text('held line'), findsOneWidget);
    });
  });

  group('payment problems', () {
    testWidgets('underpaid: amounts from the record, and the top-up only where it is open', (tester) async {
      final issue = SampleBuy.paymentIssue('b1')!;
      await pumpScreen(tester, UnderpaidScreen(agreement: SampleBuy.underpaidDeal, issue: issue), overrides: [userProfileProvider.overrideWith(_Me.new)]);
      expect(find.text(tr.buyIssueUnderTitle(naira(9000))), findsOneWidget);
      expect(find.text(naira(459000)), findsOneWidget);
      expect(find.text(tr.buyPayRemaining(naira(9000))), findsOneWidget);

      final closed = PaymentIssue(kind: issue.kind, state: issue.state, isBuyer: true, received: 450000, needed: 459000, difference: 9000, at: issue.at);
      await pumpScreen(tester, UnderpaidScreen(agreement: SampleBuy.underpaidDeal, issue: closed), overrides: [userProfileProvider.overrideWith(_Me.new)]);
      expect(find.text(tr.buyPayFullTotal(naira(459000))), findsOneWidget, reason: 'no top-up yet: pay the full total');
      expect(find.text(tr.buyUnderSafeRefund(naira(450000))), findsOneWidget);
    });

    testWidgets('overpaid: the extra and when it arrives', (tester) async {
      final issue = SampleBuy.paymentIssue('a6')!;
      await pumpScreen(tester, OverpaidScreen(agreement: SampleData.completedAgreements.first, issue: issue));
      expect(find.text(tr.buyIssueOverTitle(naira(2000))), findsOneWidget);
      expect(find.text(tr.buyGoingBack), findsOneWidget);
      expect(find.text(tr.buyWithinWorkingDays(1)), findsOneWidget);
    });

    testWidgets('name check: the buyer picks who sent it and the answer is sent', (tester) async {
      final growth = _Growth();
      final issue = SampleBuy.paymentIssue('a3')!;
      final deal = SampleData.ongoingAgreements.firstWhere((a) => a.id == 'a3');
      await pumpScreen(tester, PayerNameScreen(agreement: deal, issue: issue),
          overrides: [userProfileProvider.overrideWith(_Me.new), growthRepositoryProvider.overrideWithValue(growth)]);
      expect(find.text(tr.buyIssueNameBody(naira(340000), 'CHIOMA ADEYEMI', 'Tunde Adeyemi')), findsOneWidget);
      final confirm = find.byKey(const Key('issue-primary'));
      expect(tester.widget<ButtonStyleButton>(find.descendant(of: confirm, matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)).first).onPressed, isNull,
          reason: 'nothing chosen yet');
      await tester.tap(find.byKey(const Key('payer-family')));
      await tester.pump();
      await tester.tap(confirm);
      await settle(tester);
      expect(growth.calls.single.$1, 'answerPayerName');
      expect(growth.calls.single.$2, {'agreementId': 'a3', 'answer': 'FAMILY'});
      expect(find.text(tr.buyPayerThanks), findsOneWidget);
    });

    testWidgets('reversed, seller: told not to send, with what happens next', (tester) async {
      final issue = SampleBuy.paymentIssue('a8')!;
      final deal = SampleData.ongoingAgreements.firstWhere((a) => a.id == 'a8');
      await pumpScreen(tester, ReversedPaymentScreen(agreement: deal, issue: issue));
      expect(find.text(tr.buyIssueReversedTitle), findsOneWidget);
      expect(find.text(tr.buyRevStep2Title), findsOneWidget);
      expect(find.text(tr.buyRevNotSent), findsOneWidget);
      expect(find.text(tr.buyRevAlreadySent), findsOneWidget);
    });

    testWidgets('debited: the watch ends a day after it was sent, and Check again asks again', (tester) async {
      var checks = 0;
      final sent = DateTime(2026, 12, 8, 10, 51);
      await pumpScreen(tester, DebitedScreen(agreement: SampleBuy.underpaidDeal, sentAt: sent, bank: 'GTBank', reference: '7KQ2M-PAY', onCheckAgain: () async => checks++));
      expect(find.text(tr.buyDebTitle), findsOneWidget);
      expect(find.text(paymentProblemTime(sent.add(CleerRules.debitWatch))), findsOneWidget);
      expect(find.text('7KQ2M-PAY'), findsOneWidget);
      await tester.tap(find.byKey(const Key('issue-primary')));
      await tester.pump();
      expect(checks, 1);
    });

    testWidgets('USSD timeout: dial again, or say you were debited', (tester) async {
      var dialled = 0, debited = 0;
      await pumpScreen(tester, UssdTimeoutScreen(code: '*737*000*4829#', onDialAgain: () => dialled++, onDebited: () => debited++, onChangeMethod: () {}));
      expect(find.text(tr.buyUssdBody(CleerRules.ussdSessionSeconds)), findsOneWidget);
      expect(find.text(tr.buyUssdStep1('*737*000*4829#')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ussd-dial-again')));
      await tester.tap(find.text(tr.buyIWasDebited));
      await tester.pump();
      expect((dialled, debited), (1, 1));
    });

    testWidgets('foreign card: the extra line by line, and the naira way out', (tester) async {
      var naira0 = 0;
      final breakdown = PaymentBreakdown.of(item: 450000, feeBearer: 'SENDER');
      await pumpScreen(tester, ForeignCardScreen(breakdown: breakdown, extra: 13500, onOpen: () {}, onNairaTransfer: () => naira0++));
      expect(find.text(naira(13500)), findsOneWidget);
      expect(find.text(naira(breakdown.buyerTotal + 13500)), findsOneWidget);
      await tester.tap(find.text(tr.buyNairaInstead));
      expect(naira0, 1);
    });

    testWidgets('see it first: pay safely closes the explainer', (tester) async {
      var paid = 0;
      await pumpScreen(tester, SeeBeforePayingScreen(onPay: () => paid++));
      expect(find.text(tr.buySeeFirstTitle), findsOneWidget);
      expect(find.text(tr.buySeeFirstStep2Title), findsOneWidget);
      await tester.tap(find.byKey(const Key('see-first-pay')));
      expect(paid, 1);
    });
  });
}
