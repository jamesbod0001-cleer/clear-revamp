import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_core/config/pay_code_guard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ok = (id: true, payout: true, name: true);
  PayCodeGuard guard({required int trust, required int completed, num? amount, String? title}) => payCodeGuard(
      trust: trust, completed: completed, idVerified: ok.id, hasPayoutAccount: ok.payout, payoutInOwnName: ok.name, amount: amount, title: title);

  test('bands match rules.ts', () {
    expect(payCodeBand(trust: 30, completed: 9), PayCodeBand.atRisk);
    expect(payCodeBand(trust: 50, completed: 0), PayCodeBand.newAccount);
    expect(payCodeBand(trust: 45, completed: 2), PayCodeBand.building);
    expect(payCodeBand(trust: 60, completed: 2), PayCodeBand.good);
    expect(payCodeBand(trust: 80, completed: 2), PayCodeBand.excellent);
    expect(payCodeBand(trust: null, completed: null), PayCodeBand.newAccount);
    expect(payCodeBand(trust: null, completed: 3), PayCodeBand.building);
    expect(payCodeBand(trust: 0, completed: 3), PayCodeBand.atRisk);
  });

  test('a cheap item from a good seller goes live; a dear one needs a photo and a check', () {
    expect(guard(trust: 70, completed: 5, amount: 45000, title: 'Wireless headphones').stateAfterTurnOn(hasProof: false), PayCodeState.live);
    final dear = guard(trust: 82, completed: 12, amount: CleerRules.payCodePhotoAbove + 1, title: 'Sofa');
    expect(dear.stateAfterTurnOn(hasProof: false), PayCodeState.proof);
    expect(dear.stateAfterTurnOn(hasProof: true), PayCodeState.review);
  });

  test('new accounts: photo always, capped; electronics always checked', () {
    final g = guard(trust: 50, completed: 0, amount: 10000);
    expect(g.needsPhoto, isTrue);
    expect(g.maxPerBuyer, 50000);
    expect(guard(trust: 50, completed: 0, amount: 60000).blockers, [PayCodeBlocker.overLimit]);
    expect(guard(trust: 90, completed: 30, amount: 20000, title: 'iPhone 12').needsReview, isTrue);
  });

  test('blockers', () {
    final g = payCodeGuard(trust: 30, completed: 1, idVerified: false, hasPayoutAccount: false, payoutInOwnName: false, amount: 1000);
    expect(g.blockers, [PayCodeBlocker.idNotVerified, PayCodeBlocker.noPayoutAccount, PayCodeBlocker.scoreTooLow]);
    expect(g.stateAfterTurnOn(hasProof: true), PayCodeState.setup);
  });

  test('codes', () {
    expect(normalizePayCode(' head-45 '), 'HEAD45');
    expect(validPayCode('HEAD45'), isTrue);
    expect(validPayCode('HEAD'), isFalse);
    expect(spokenPayCode('HEAD45'), 'H-E-A-D-4-5');
    expect(payCodeOpen(null), isTrue);
    expect(payCodeOpen(PayCodeState.review), isFalse);
    expect(payCodeStateFrom('PAUSED'), PayCodeState.paused);
  });

  test('early payout', () {
    final now = DateTime.utc(2026, 12, 8, 12);
    final plan = earlyPayoutPlan(trust: 91, level: 'SILVER', now: now, bookedInCleer: true, amount: 450000, outstanding: 0);
    expect(plan.eligible, isTrue);
    expect(plan.early, 225000);
    expect(plan.rest, 225000);
    expect(
        earlyPayoutPlan(trust: 79, level: null, now: now, bookedInCleer: false, amount: 1000, outstanding: 0, lastLostDisputeAt: DateTime.utc(2026, 11, 1)).blockers,
        [EarlyPayoutBlocker.score, EarlyPayoutBlocker.recentLostDispute, EarlyPayoutBlocker.notBookedInCleer]);
    expect(earlyPayoutPlan(trust: 90, level: null, now: now, bookedInCleer: true, amount: 450000, outstanding: 300000).blockers, [EarlyPayoutBlocker.overCap]);
  });

  test('fee plans: today’s flat fee is the default; the proposal is data', () {
    expect(CleerRules.activeFeePlan.id, 'flat');
    expect(CleerRules.activeFeePlan.feeFor(45000), 900);
    final p = CleerRules.simpleFeePlanProposal;
    expect(p.feeFor(100000, completedDeals: 2), 0);
    expect(p.feeFor(4000, completedDeals: 9), 0);
    expect(p.feeFor(100000, completedDeals: 9), 1500);
    expect(p.feeFor(1000000, completedDeals: 9), 5000);
  });
}
