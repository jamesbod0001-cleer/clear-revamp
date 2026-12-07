// v7 · cancellation & refund state machine — a faithful, pure port of amplify/functions/shared/cancel.ts
// (+ the funding guard, webhook and process-refund rules). The UI only renders cancelOptions() and calls actions;
// it never decides anything itself. Covered by web/tests/cancel.test.js.
import { RULES, refundBreakdown, paidByBuyer, FEE_POLICY } from '../../rules.js';

const C = RULES.cancellation;
const H = 3_600_000, DAY = 86_400_000;
const FUNDED = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'];
const PRE_PAYMENT = ['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING'];

export class CancelError extends Error {
  constructor(code, msg) { super(msg); this.code = code; }
}
const fail = (code, msg = code) => { throw new CancelError(code, msg); };
const ev = (s, who, text) => ({ ...s, log: [...s.log, { at: s.now, who, text }] });

/** initiatorRole SENDER = buyer created it (seller accepts first); RECIPIENT = seller's request / payment link. */
export function createAgreement({ amount, feeBearer = 'SENDER', initiatorRole = 'SENDER', deliveryDays = null, now = Date.UTC(2026, 9, 26, 9) }) {
  const { fee, paid } = paidByBuyer(amount, feeBearer);
  const s = {
    amount, feeBearer, initiatorRole, fee, toPay: paid, deliveryDays, now, createdAt: now,
    status: initiatorRole === 'SENDER' ? 'AWAITING_RECIPIENT' : 'AWAITING_FUNDING',
    acceptBy: initiatorRole === 'SENDER' ? now + C.acceptMs : null, acceptedAt: initiatorRole === 'SENDER' ? null : now,
    payBy: null, paid: 0, fundedAt: null, deliverBy: null, shipped: false, noDeliveryNotified: false,
    request: null, cancelReason: null, cancelledAt: null, refund: null, recovery: null, dispute: null, sellerPayout: null,
    log: [],
  };
  return ev(s, initiatorRole === 'SENDER' ? 'buyer' : 'seller', `Created ${initiatorRole === 'SENDER' ? 'by the buyer · waiting for the seller to accept' : 'by the seller · buyer can pay now'}`);
}

/** Mirror of cancelOptions() on the server. viewer: 'buyer' | 'seller'. */
export function cancelOptions(s, viewer) {
  const buyer = viewer === 'buyer';
  const preview = reason => (s.paid ? refundBreakdown({ paid: s.paid, gatewayFee: s.fee, reason }) : null);
  const pending = s.request && ['PENDING', 'REVIEW'].includes(s.request.status);
  const noDeliveryFrom = s.deliverBy ? s.deliverBy + C.deliveryGraceMs : null;
  return {
    status: s.status, isBuyer: buyer, paid: s.paid, shipped: s.shipped,
    canAccept: !buyer && s.status === 'AWAITING_RECIPIENT',
    canPay: buyer && s.status === 'AWAITING_FUNDING' && !!s.acceptedAt && (!s.payBy || s.now < s.payBy),
    canCancelNow: PRE_PAYMENT.includes(s.status),
    canRequest: FUNDED.includes(s.status) && !pending && (!buyer || !s.shipped),
    mustDispute: FUNDED.includes(s.status) && buyer && s.shipped,
    canNoDelivery: FUNDED.includes(s.status) && buyer && !s.shipped && !!noDeliveryFrom && s.now >= noDeliveryFrom,
    noDeliveryFrom,
    request: s.request && { ...s.request, byMe: s.request.by === viewer, needsReview: s.amount > C.reviewAbove },
    acceptBy: s.acceptBy, payBy: s.payBy,
    refundPreview: { MUTUAL: preview('MUTUAL'), SELLER_CANCEL: preview('SELLER_CANCEL'), SELLER_NO_DELIVERY: preview('SELLER_NO_DELIVERY') },
  };
}

function finalize(s, reason, who) {
  const status = reason === 'SELLER_DECLINED' ? 'REJECTED' : 'CANCELLED';
  let out = { ...s, status, cancelReason: reason, cancelledAt: s.now };
  if (s.paid > 0) {                                    // process-refund
    const b = refundBreakdown({ paid: s.paid, gatewayFee: s.fee, reason });
    out.refund = { ...b, status: 'PENDING', at: s.now };
    if (b.recoverFromSeller > 0) out.recovery = { amount: b.recoverFromSeller, status: 'OPEN' };
    out = ev(out, 'system', `Refund ${fmt(b.refund)} started · ${b.feeKept ? `${fmt(b.feeKept)} fee kept` : b.recoverFromSeller ? 'fee refunded, recovered from seller' : 'fee refunded, Cleer absorbs'}`);
  }
  return ev(out, who, `${status === 'REJECTED' ? 'Declined' : 'Cancelled'} · ${FEE_POLICY[reason].label}`);
}

/** Who asked decides who carries the fee: buyer's choice → MUTUAL (fee kept); seller's request → SELLER_CANCEL (full refund, fee recovered from seller). */
export const agreedReason = r => (r.by === 'seller' ? 'SELLER_CANCEL' : 'MUTUAL');
const fmt = n => '₦' + Math.round(n).toLocaleString('en-NG');
const other = v => (v === 'buyer' ? 'seller' : 'buyer');

export const actions = {
  accept(s) {
    if (s.status !== 'AWAITING_RECIPIENT') fail('NOT_ALLOWED', 'Nothing to accept.');
    return ev({ ...s, status: 'AWAITING_FUNDING', acceptedAt: s.now, payBy: s.now + C.payAfterAcceptMs }, 'seller', 'Accepted · buyer has 48h to pay');
  },
  pay(s) {                                             // limit-guard + webhook
    if (s.status !== 'AWAITING_FUNDING') fail('NOT_PAYABLE', 'This agreement is not waiting for payment.');
    if (s.initiatorRole === 'SENDER' && !s.acceptedAt) fail('NOT_ACCEPTED', 'The seller hasn’t accepted yet.');
    if (s.payBy && s.now >= s.payBy) fail('PAY_EXPIRED', 'The time to pay has passed.');
    const deliverBy = s.deliveryDays != null ? s.now + s.deliveryDays * DAY : s.now + C.defaultDeliveryDays * DAY;
    return ev({ ...s, status: 'IN_PROGRESS', paid: s.toPay, fundedAt: s.now, deliverBy }, 'buyer', `Paid ${fmt(s.toPay)} into escrow (fee ${fmt(s.fee)})`);
  },
  ship(s) {
    if (!FUNDED.includes(s.status) || s.shipped) fail('NOT_ALLOWED');
    return ev({ ...s, shipped: true }, 'seller', 'Shipped · tracking added');
  },
  deliver(s) {
    if (!s.shipped || s.status !== 'IN_PROGRESS') fail('NOT_ALLOWED');
    return ev({ ...s, status: 'READY_FOR_RELEASE' }, 'system', 'Delivered · 24h inspection window started');
  },
  cancelNow(s, viewer) {
    const o = cancelOptions(s, viewer);
    if (!o.canCancelNow) fail('NOT_ALLOWED', o.mustDispute ? 'It’s on its way. Report a problem instead.' : 'Ask the other side to cancel.');
    const decline = viewer === 'seller' && s.status === 'AWAITING_RECIPIENT';
    return finalize(s, decline && s.paid ? 'SELLER_DECLINED' : 'UNPAID', viewer);
  },
  requestCancel(s, viewer, reason) {
    const o = cancelOptions(s, viewer);
    if (!o.canRequest) fail('NOT_ALLOWED', o.mustDispute ? 'It’s on its way, so cancelling needs a dispute.' : 'You can’t ask to cancel right now.');
    if (!reason || reason.trim().length < 5) fail('REASON_REQUIRED', 'Tell the other side why.');
    return ev({ ...s, request: { by: viewer, reason: reason.trim(), at: s.now, respondBy: s.now + C.requestReplyMs, status: 'PENDING' } }, viewer, `Asked to cancel: “${reason.trim()}” · 24h to reply`);
  },
  withdraw(s, viewer) {
    if (s.request?.status !== 'PENDING' || s.request.by !== viewer) fail('NOT_ALLOWED');
    return ev({ ...s, request: { ...s.request, status: 'WITHDRAWN' } }, viewer, 'Withdrew the cancel request');
  },
  respond(s, viewer, accept) {
    if (s.request?.status !== 'PENDING' || s.request.by === viewer) fail('NOT_ALLOWED', 'There’s no request waiting for you.');
    if (!FUNDED.includes(s.status)) fail('CHANGED');
    if (!accept) return ev({ ...s, request: { ...s.request, status: 'DECLINED' } }, viewer, 'Declined the cancel request · agreement continues');
    if (s.amount > C.reviewAbove) return ev({ ...s, request: { ...s.request, status: 'REVIEW' } }, viewer, 'Agreed to cancel · over ₦50,000, sent to Cleer review');
    return finalize({ ...s, request: { ...s.request, status: 'APPROVED' } }, agreedReason(s.request), viewer);
  },
  noDelivery(s) {
    if (!cancelOptions(s, 'buyer').canNoDelivery) fail('NOT_ALLOWED', 'Not available yet.');
    return finalize(s, 'SELLER_NO_DELIVERY', 'buyer');
  },
  adminApprove(s) {
    if (s.request?.status !== 'REVIEW') fail('NOT_IN_REVIEW');
    return finalize({ ...s, request: { ...s.request, status: 'APPROVED' } }, agreedReason(s.request), 'cleer');
  },
  adminReject(s) {
    if (s.request?.status !== 'REVIEW') fail('NOT_IN_REVIEW');
    return ev({ ...s, request: { ...s.request, status: 'REVIEW_REJECTED' } }, 'cleer', 'Review rejected · agreement continues');
  },
  disputeForBuyer(s) {
    if (!['DISPUTED', ...FUNDED].includes(s.status)) fail('NOT_ALLOWED');
    return finalize({ ...s, dispute: { ...(s.dispute ?? {}), decision: 'REFUND_BUYER' } }, 'DISPUTE_BUYER', 'cleer');
  },
  refundArrives(s) {
    if (s.refund?.status !== 'PENDING') fail('NOT_ALLOWED');
    return ev({ ...s, refund: { ...s.refund, status: 'SUCCESSFUL' } }, 'system', 'Refund arrived');
  },
  /** Seller's NEXT payout on another agreement: process-payouts deducts open recoveries. */
  nextSellerPayout(s, gross = 50_000) {
    const deduct = s.recovery?.status === 'OPEN' ? Math.min(s.recovery.amount, Math.max(0, gross - 100)) : 0;
    return ev({ ...s, recovery: deduct ? { ...s.recovery, status: 'RECOVERED' } : s.recovery, sellerPayout: { gross, deduct, net: gross - deduct } }, 'system', `Seller’s next payout ${fmt(gross)}${deduct ? ` − ${fmt(deduct)} fee recovery = ${fmt(gross - deduct)}` : ''}`);
  },
};

/** Moves the clock and runs sweepCancellations() exactly like evaluate-deadlines does every 5 minutes. */
export function advance(s0, ms) {
  let s = { ...s0, now: s0.now + ms };
  if (s.status === 'AWAITING_RECIPIENT' && s.acceptBy && s.now >= s.acceptBy) s = finalize(s, s.paid ? 'NOT_ACCEPTED' : 'UNPAID', 'system');
  if (s.status === 'AWAITING_FUNDING' && s.payBy && s.now >= s.payBy) s = finalize(s, 'PAY_EXPIRED', 'system');
  if (FUNDED.includes(s.status)) {
    if (s.request?.status === 'PENDING' && s.now >= s.request.respondBy) {
      s = ev({ ...s, request: { ...s.request, status: 'EXPIRED' }, status: 'DISPUTED', dispute: { reason: 'CANCEL_NOT_ANSWERED', respondBy: s.now + RULES.disputes.responseMs } }, 'system', 'No reply in 24h → dispute opened, Cleer decides');
    } else if (!s.noDeliveryNotified && s.deliverBy && !s.shipped && s.now >= s.deliverBy + C.deliveryGraceMs) {
      s = ev({ ...s, noDeliveryNotified: true }, 'system', 'Delivery overdue · buyer can now cancel for a full refund');
    }
  }
  return s;
}

/** Ready-made scenarios — each is a real sequence of actions, not a hand-set state. */
export const SCENARIOS = [
  ['buyer-created', 'Buyer starts · seller accepts · pay', a => a],
  ['accepted', 'Seller accepted, waiting for payment', a => actions.accept(a)],
  ['paid', 'Paid, not shipped', a => actions.pay(actions.accept(a))],
  ['request', 'Seller asked to cancel', a => actions.requestCancel(actions.pay(actions.accept(a)), 'seller', 'Out of stock')],
  ['shipped', 'Shipped (buyer must dispute)', a => actions.ship(actions.pay(actions.accept(a)))],
  ['overdue', 'Delivery overdue', a => advance(actions.pay(actions.accept(a)), (C.defaultDeliveryDays * DAY) + C.deliveryGraceMs)],
  ['pay-expired', 'Buyer never paid (48h)', a => advance(actions.accept(a), C.payAfterAcceptMs)],
  ['no-accept', 'Seller never accepted (72h)', a => advance(a, C.acceptMs)],
];
export { H, DAY };
