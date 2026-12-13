import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer_api/cleer_api.dart' show GrowthRepository, growthRepositoryProvider;
import 'package:result_dart/result_dart.dart';
import 'package:cleer/domain/providers/guest/sample_svc.dart';
import 'package:cleer/domain/providers/service/service_provider.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/service/service_common.dart';
import 'package:cleer/ui/service/service_deposit_screens.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

final _guest = [guestModeProvider.overrideWith(_GuestOn.new)];

/// Answers the growth actions the no-show page uses, and records them.
class _Growth extends Fake implements GrowthRepository {
  final calls = <String, Map<String, dynamic>>{};
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls[action] = payload;
    return Success(<String, dynamic>{'ok': true});
  }
}
const _tall = Size(390, 1600);

void main() {
  testWidgets('Dep-1 → Dep-2 in preview: usual deposits come from the rules, and the split follows the choice', (tester) async {
    await pumpScreen(tester, const DepKindScreen(), overrides: _guest, size: _tall);
    expect(find.text(tr.svcKindQuestion), findsOneWidget);
    expect(find.text(tr.svcPercentDeposit(OrderKind.cake.depositPercent!)), findsWidgets);
    expect(find.text(tr.svcYouChoose), findsOneWidget);

    await tester.tap(find.byKey(const Key('svc-kind-cake')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('svc-kind-next')));
    await settle(tester);

    // The sample order is filled in: price, collection day and the cake's usual deposit.
    final price = 45000.0;
    final usual = DepositPlan(price: price, percent: OrderKind.cake.depositPercent!, collectionDay: svcToday().add(const Duration(days: 11)), startDaysBefore: CleerRules.depositStartDayChoices.first);
    expect(find.text(naira(usual.deposit)), findsWidgets);
    expect(find.byKey(const Key('svc-dep-explain')), findsOneWidget);
    expect(find.text(tr.svcStartExplain(svcDay(usual.startDay), naira(usual.deposit), 'Amaka')), findsOneWidget);

    final low = CleerRules.depositPercentChoices.first;
    await tester.tap(find.byKey(Key('svc-pct-$low')));
    await settle(tester);
    final lower = DepositPlan(price: price, percent: low, collectionDay: usual.collectionDay, startDaysBefore: usual.startDaysBefore);
    expect(find.text(naira(lower.deposit)), findsOneWidget);
    expect(find.text(naira(lower.balance)), findsOneWidget);

    await tester.tap(find.byKey(const Key('svc-deposit-send')));
    await settle(tester);
    // Dep-4: the seller's view of the paid sample order, with "I have started" on the start day.
    expect(find.text(tr.svcPaidDeposit('Amaka')), findsOneWidget);
    expect(find.text(tr.svcIHaveStarted), findsOneWidget);
    await tester.tap(find.byKey(const Key('svc-order-primary')));
    await settle(tester);
    expect(find.byKey(const Key('svc-started')), findsOneWidget);
  });

  testWidgets('Dep-3 terms card shows the dated cancel terms from the deal', (tester) async {
    final deal = SvcSamples.deals().firstWhere((d) => d.agreement.id == SvcSamples.cakeId);
    final plan = deal.deposit!;
    await pumpScreen(tester, Scaffold(body: ListView(children: [OrderTermsCard(agreement: deal.agreement)])), overrides: _guest, size: _tall);
    expect(find.text(naira(plan.deposit)), findsWidgets);
    expect(find.textContaining(tr.svcCancelBefore(svcDay(plan.startDay))), findsOneWidget);
    expect(find.textContaining(tr.svcCancelFrom(svcDay(plan.startDay))), findsOneWidget);
    expect(find.byKey(const Key('svc-need-cancel')), findsOneWidget);
  });

  testWidgets('Dep-6 in preview: after the start day the seller keeps the deposit, the rest comes back', (tester) async {
    await pumpScreen(tester, const DepCancelScreen(id: SvcSamples.cakeId), overrides: _guest, size: _tall);
    final plan = SvcSamples.deals().firstWhere((d) => d.agreement.id == SvcSamples.cakeId).deposit!;
    final outcome = plan.cancelOutcome(today: svcToday(), paid: plan.price);
    expect(outcome.started, isTrue);
    final box = find.byKey(const Key('svc-cancel-outcome'));
    expect(find.descendant(of: box, matching: find.text(naira(outcome.backToBuyer))), findsWidgets);
    expect(find.descendant(of: box, matching: find.text(naira(outcome.sellerKeeps))), findsWidgets);
    expect(find.descendant(of: box, matching: find.text(naira(plan.price))), findsOneWidget);
    expect(find.text(tr.svcAskMoveDate), findsOneWidget);
    expect(find.text(tr.svcCancelAnyway), findsOneWidget);
  });

  testWidgets('Dep-7 in preview: they came, the balance is asked for', (tester) async {
    await pumpScreen(tester, const DepNoShowScreen(id: SvcSamples.cakeId), overrides: _guest, size: _tall);
    expect(find.text(tr.svcDepositIsYours), findsOneWidget);
    await tester.tap(find.byKey(const Key('svc-she-came')));
    await settle(tester);
    expect(find.byKey(const Key('svc-handed')), findsOneWidget);
  });

  testWidgets('Dep-7 in preview: as on the board, Cleer messaged the customer, the deposit is theirs, open until a time', (tester) async {
    await pumpScreen(tester, const DepNoShowScreen(id: SvcSamples.cakeId), overrides: _guest, size: _tall);
    expect(find.text(tr.svcDidntComeTitle('Amaka')), findsOneWidget);
    expect(find.text(tr.svcNoShowMessaged('Amaka', 3)), findsOneWidget);
    expect(find.textContaining('No answer since'), findsOneWidget);
    expect(find.text(tr.svcSheCame), findsOneWidget);
    await snap(tester, 'dep7-no-show');
  });

  group('Dep-7 for a signed-in seller', () {
    final sample = SvcSamples.deals().firstWhere((d) => d.agreement.id == SvcSamples.cakeId);
    final deal = OrderDeal(sample.agreement.copyWith(id: 'real-7'), sample.milestones);
    Future<_Growth> open(WidgetTester tester, Map<String, dynamic> state) async {
      final growth = _Growth();
      await pumpScreen(tester, const DepNoShowScreen(id: 'real-7'), overrides: [
        guestModeProvider.overrideWith(_GuestOff.new),
        orderDealProvider('real-7').overrideWith((ref) async => deal),
        depositNoShowProvider('real-7').overrideWith((ref) async => state),
        growthRepositoryProvider.overrideWithValue(growth),
      ], size: _tall);
      await settle(tester);
      return growth;
    }

    testWidgets('an answer from the customer is shown first', (tester) async {
      await open(tester, {'nudges': ['2026-12-16T11:05:00.000Z'], 'replied': true, 'closeAt': 0, 'canClose': false, 'depositPaidOut': true});
      expect(find.text(tr.svcNoShowReplied('Amaka')), findsOneWidget);
    });

    testWidgets('closing before the time says when it can close, and sends nothing', (tester) async {
      final growth = await open(tester, {'nudges': [], 'replied': false, 'closeAt': DateTime.now().add(const Duration(hours: 3)).millisecondsSinceEpoch, 'canClose': false, 'depositPaidOut': true});
      await tester.tap(find.text(tr.svcCloseOrder));
      await settle(tester);
      expect(find.textContaining('You can close the order after'), findsOneWidget);
      expect(growth.calls.containsKey('closeNoShow'), isFalse);
    });

    testWidgets('after the time the seller closes the order on the server', (tester) async {
      final growth = await open(tester, {'nudges': ['2026-12-16T11:05:00.000Z', '2026-12-16T12:05:00.000Z', '2026-12-16T13:05:00.000Z'], 'replied': false,
        'closeAt': DateTime.now().subtract(const Duration(minutes: 5)).millisecondsSinceEpoch, 'canClose': true, 'depositPaidOut': true});
      expect(find.text(tr.svcNoShowMessaged('Amaka', 3)), findsOneWidget);
      await tester.tap(find.text(tr.svcCloseOrder));
      await settle(tester);
      expect(growth.calls['closeNoShow'], {'agreementId': 'real-7'});
      expect(find.text(tr.svcOrderClosed), findsOneWidget);
    });
  });

  testWidgets('Dep-4 for a signed-in seller whose customer has not paid offers the payment link', (tester) async {
    final sample = SvcSamples.deals().firstWhere((d) => d.agreement.id == SvcSamples.cakeId);
    final unpaid = OrderDeal(sample.agreement.copyWith(id: 'real-1', status: AgreementStatus.awaitingFunding), sample.milestones);
    await pumpScreen(tester, const DepOrderScreen(id: 'real-1'), overrides: [
      guestModeProvider.overrideWith(_GuestOff.new),
      orderDealProvider('real-1').overrideWith((ref) async => unpaid),
    ], size: _tall);
    expect(find.text(tr.svcWaitingToPay('Amaka')), findsOneWidget);
    expect(find.text(tr.svcSharePayLink), findsOneWidget);
    expect(find.text(tr.svcIHaveStarted), findsNothing);
  });
}
