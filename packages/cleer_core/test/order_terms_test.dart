import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_core/config/order_terms.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

void main() {
  group('order kinds', () {
    test('each kind has the usual deposit or its parts', () {
      expect(OrderKind.cake.depositPercent, CleerRules.depositDefaultPercent['cake']);
      expect(OrderKind.makeup.depositPercent, CleerRules.depositDefaultPercent['makeup']);
      expect(OrderKind.owambeFood.depositPercent, isNull);
      expect(OrderKind.owambeFood.partPercents, CleerRules.eventPartPercents);
      expect(OrderKind.asoEbi.partPercents, CleerRules.tailorStagePercents);
      for (final k in OrderKind.values) {
        expect(k.depositPercent != null || k.partPercents != null, isTrue, reason: k.name);
        expect(OrderKindRules.fromId(k.name), k);
      }
      expect(OrderKindRules.fromId('nope'), isNull);
    });
  });

  group('deposit plan', () {
    final plan = DepositPlan(price: 45000, percent: 50, collectionDay: d(2026, 12, 19), startDaysBefore: 2);

    test('splits the price into deposit and balance, and dates the start', () {
      expect(plan.deposit, 22500);
      expect(plan.balance, 22500);
      expect(plan.startDay, d(2026, 12, 17));
      expect(plan.reminderDay, d(2026, 12, 18));
      final odd = DepositPlan(price: 45001, percent: 30, collectionDay: d(2026, 12, 19), startDaysBefore: 2);
      expect(odd.deposit + odd.balance, 45001);
    });

    test('cancelling before the start gives everything back; from the start the seller keeps the deposit', () {
      final before = plan.cancelOutcome(today: d(2026, 12, 16), paid: 22500);
      expect(before.backToBuyer, 22500);
      expect(before.sellerKeeps, 0);
      expect(before.notOwed, 22500);
      expect(before.started, isFalse);
      final after = plan.cancelOutcome(today: d(2026, 12, 18), paid: 22500);
      expect(after.backToBuyer, 0);
      expect(after.sellerKeeps, 22500);
      expect(after.started, isTrue);
      // The whole price paid upfront: only the balance comes back.
      final full = plan.cancelOutcome(today: d(2026, 12, 17), paid: 45000);
      expect(full.backToBuyer, 22500);
      expect(full.notOwed, 0);
    });

    test('refuses plans that cannot work', () {
      final today = d(2026, 12, 8);
      expect(plan.problem(today: today), isNull);
      expect(DepositPlan(price: 0, percent: 50, collectionDay: d(2026, 12, 19), startDaysBefore: 2).problem(today: today), DepositPlanProblem.price);
      expect(DepositPlan(price: 1000, percent: 95, collectionDay: d(2026, 12, 19), startDaysBefore: 2).problem(today: today), DepositPlanProblem.percent);
      expect(DepositPlan(price: 1000, percent: 50, collectionDay: today, startDaysBefore: 2).problem(today: today), DepositPlanProblem.collectionDay);
      expect(DepositPlan(price: 1000, percent: 50, collectionDay: d(2026, 12, 19), startDaysBefore: 7).problem(today: today), DepositPlanProblem.startDays);
      expect(DepositPlan(price: 1000, percent: 50, collectionDay: d(2026, 12, 19), startDaysBefore: 7).problem(today: today, trustScore: CleerRules.depositEarlyStartTrustMin), isNull);
      expect(DepositPlan(price: 1000, percent: 50, collectionDay: d(2026, 12, 10), startDaysBefore: 2).problem(today: today), DepositPlanProblem.tooLate);
    });

    test('offers only start days still ahead', () {
      final soon = DepositPlan(price: 1000, percent: 50, collectionDay: d(2026, 12, 11), startDaysBefore: 2);
      expect(soon.startDayChoices(today: d(2026, 12, 8)), [2]);
      expect(plan.startDayChoices(today: d(2026, 12, 8)), CleerRules.depositStartDayChoices);
    });

    test('round-trips through the terms kept on the deal', () {
      final terms = plan.toTerms(OrderKind.cake, collectionTime: '10:00');
      expect(terms['startDate'], '2026-12-17');
      expect(terms['collectionDate'], '2026-12-19');
      final back = DepositPlan.fromTerms(terms, 45000)!;
      expect(back.startDay, plan.startDay);
      expect(back.deposit, plan.deposit);
      expect(DepositPlan.fromTerms({'kind': 'STAGED'}, 45000), isNull);
      expect(DepositPlan.fromTerms(null, 45000), isNull);
    });
  });

  group('event plan', () {
    final plan = EventPlan(total: 850000, eventDay: d(2026, 12, 26), paidDay: d(2026, 12, 6));

    test('splits into three dated parts that add up', () {
      expect(plan.amounts, [170000, 425000, 255000]);
      expect(plan.depositReleaseDay, d(2026, 12, 13));
      expect(plan.shoppingDueDay, d(2026, 12, 22));
      expect(plan.shoppingReleaseDay, d(2026, 12, 23));
      expect(plan.balanceDueDay, d(2026, 12, 24));
      expect(plan.parts.last.release, isNull);
      expect(plan.possible(today: d(2026, 12, 6)), isTrue);
    });

    test('tiered cancellation follows the dates', () {
      expect(plan.cancelOutcome(today: d(2026, 12, 10), paid: 170000).sellerKeeps, plan.earlyCancelKeep);
      expect(plan.cancelOutcome(today: d(2026, 12, 15), paid: 170000).sellerKeeps, 170000);
      final late = plan.cancelOutcome(today: d(2026, 12, 23), paid: 850000);
      expect(late.sellerKeeps, 595000);
      expect(late.backToBuyer, 255000);
    });
  });

  group('staged jobs', () {
    test('split by percents keeps the total', () {
      expect(splitByPercents(25000, CleerRules.tailorStagePercents), [10000, 8000, 7000]);
      final parts = splitByPercents(99999, [33, 33, 34]);
      expect(parts.reduce((a, b) => a + b), 99999);
    });

    test('stages must add up, be named and be dated ahead', () {
      final today = d(2026, 12, 8);
      final ok = [
        StageDraft(name: 'Deposit', amount: 140000, trigger: StageTrigger.onStart, day: d(2026, 12, 10)),
        StageDraft(name: 'Walls', amount: 160000, trigger: StageTrigger.onApproval, day: d(2026, 12, 20)),
      ];
      expect(stagedJobProblem(total: 300000, stages: ok, today: today), isNull);
      expect(stagedJobProblem(total: 310000, stages: ok, today: today), StagedJobProblem.sum);
      expect(stagedJobProblem(total: 300000, stages: [ok.first.copyWith(name: ' '), ok.last], today: today), StagedJobProblem.stages);
      expect(stagedJobProblem(total: 300000, stages: [ok.first.copyWith(day: d(2026, 12, 1)), ok.last], today: today), StagedJobProblem.dates);
      final terms = stagedTerms(kind: OrderKind.asoEbi, stages: ok, measurements: {'Bust': '36'}, readyDay: d(2026, 12, 19));
      expect(stageTriggersOf(terms, 3), [StageTrigger.onStart, StageTrigger.onApproval, StageTrigger.onApproval]);
      expect(terms['readyDate'], '2026-12-19');
    });

    test('Lagos day is an hour ahead of UTC', () {
      expect(lagosDay(DateTime.utc(2026, 12, 8, 23, 30)), d(2026, 12, 9));
      expect(parseDayId('2026-02-30'), isNull);
    });
  });
}
