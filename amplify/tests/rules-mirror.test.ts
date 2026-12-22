// The app keeps its own copy of the money and time rules (packages/cleer_core/lib/config/cleer_rules.dart). This
// writes the server's figures to a fixture, and packages/cleer_core/test/rules_mirror_test.dart checks the app's copy
// against it, so the two can never drift apart unnoticed. Regenerate with UPDATE_RULES_MIRROR=1.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync } from 'node:fs';
import { RULES } from '../functions/shared/rules';

const H = 3_600_000, MIN = 60_000;
const R = RULES as any;
export const mirror = () => ({
  note: 'Generated from amplify/functions/shared/rules.ts by amplify/tests/rules-mirror.test.ts. Do not edit by hand.',
  naira: {
    limitPhone: R.limits.PHONE, limitId: R.limits.NIN, limitBoth: R.limits.BOTH, limitBusiness: R.limits.BUSINESS,
    mutualCancelReviewAbove: R.mutualCancelReviewAbove, minDealAmount: R.minDealAmount,
    payoutSendCostSmallUpTo: R.payouts.sendCost.tiers[0].upTo, payoutSendCostSmall: R.payouts.sendCost.tiers[0].cost,
    payoutSendCostMediumUpTo: R.payouts.sendCost.tiers[1].upTo, payoutSendCostMedium: R.payouts.sendCost.tiers[1].cost,
    payoutSendCostLarge: R.payouts.sendCost.above,
    newSellerOrderCap: R.orders.newSellerOrderCapNgn,
  },
  rates: {
    gatewayFeeRate: R.fees.gatewayRate, feeFlat: R.fees.flat, feeMin: R.fees.min, feeCap: R.fees.cap, internationalCardRate: R.fees.internationalCardRate, cleerServiceFeeRate: R.fees.cleerServiceRate,
    silverCashbackRate: R.fees.cashback.SILVER, goldCashbackRate: R.fees.cashback.GOLD, payoutNameMatchMin: R.payouts.nameMatchMin,
  },
  minutes: {
    inspectionStandard: R.inspection.standardMs / MIN, inspectionPerishable: R.inspection.perishableMs / MIN,
    inspectionGold: R.inspection.goldMs / MIN, milestoneSilence: R.inspection.milestoneSilenceMs / MIN,
    internationalInspection: R.international.inspectionMs / MIN,
    disputeResponse: R.disputes.responseMs / MIN, disputeDecision: R.disputes.decisionMs / MIN,
    newPayoutBankHold: R.payouts.newBankHoldMs / MIN, changedPayoutBankHold: R.payouts.changedBankHoldMs / MIN,
    sellerAcceptWindow: R.cancellation.acceptMs / MIN, payAfterAcceptWindow: R.cancellation.payAfterAcceptMs / MIN,
    cancelRequestReply: R.cancellation.requestReplyMs / MIN, deliveryGrace: R.cancellation.deliveryGraceMs / MIN,
    openLinkAcceptWindow: R.cancellation.openLinkAcceptMs / MIN, bankDealAcceptWindow: R.cancellation.bankDealAcceptMs / MIN,
    priceProposalAnswer: R.cancellation.priceProposalAnswerMs / MIN,
    releaseCoolOff: R.release.coolOffMs / MIN, releaseReportCutoff: R.release.reportCutoffMs / MIN, extraCheckTime: R.release.extraCheckMs / MIN,
    passwordResetReleaseWait: R.security.passwordResetReleaseWaitMs / MIN,
    underpaidTopUp: R.paymentIssues.underpaidTopUpMs / MIN, debitWatch: R.paymentIssues.debitWatchMs / MIN, reversalRepay: R.paymentIssues.reversalRepayMs / MIN,
    courierQuoteHold: R.delivery.quoteHoldMs / MIN,
    bookingNoShowWait: R.orders.bookingNoShowWaitMs / MIN, serviceCodeLock: R.orders.serviceCodeLockMs / MIN, serviceCodeValid: R.orders.serviceCodeValidMs / MIN,
  },
  counts: {
    defaultDeliveryDays: R.cancellation.defaultDeliveryDays, internationalDeliveryDays: R.international.defaultDeliveryDays,
    overpaidRefundWorkingDays: R.paymentIssues.overpaidRefundWorkingDays, ussdSessionSeconds: R.paymentIssues.ussdSessionSeconds,
    riderLinkDays: R.delivery.riderLinkDays, riderNearMinutes: R.delivery.riderNearMinutes, riderCitySpeedKmh: R.delivery.riderCitySpeedKmh,
    courierFindHours: R.delivery.courierFindMs / H,
    quietFromHour: R.comeBack.quietFromHour, quietToHour: R.comeBack.quietToHour, suggestionsPerDay: R.comeBack.suggestionsPerDay,
    lowStockAt: R.comeBack.lowStockAt, buyAgainCandidates: R.comeBack.buyAgainCandidates, buyAgainShown: R.comeBack.buyAgainShown, payAgainShown: R.comeBack.payAgainShown,
    bookingNoShowPercent: R.orders.bookingNoShowPercent, serviceCodeAttempts: R.orders.serviceCodeAttempts,
  },
});

test('the rules fixture the app is checked against matches the server rules', () => {
  const file = new URL('../../packages/cleer_core/test/fixtures/rules_mirror.json', import.meta.url);
  const text = `${JSON.stringify(mirror(), null, 2)}\n`;
  if (process.env.UPDATE_RULES_MIRROR === '1') writeFileSync(file, text);
  assert.equal(readFileSync(file, 'utf8'), text, 'Rules changed: run with UPDATE_RULES_MIRROR=1 and update cleer_rules.dart to match.');
  for (const group of Object.values(mirror())) if (typeof group === 'object') for (const [k, v] of Object.entries(group)) assert.ok(Number.isFinite(v), k);
});
