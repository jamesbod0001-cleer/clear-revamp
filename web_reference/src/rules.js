// v6 · single source of truth for product rules (web reference app).
// Mirrors packages/cleer_core/lib/config/cleer_rules.dart and amplify/functions/shared/rules.ts.
const H = 3_600_000;

export const RULES = Object.freeze({
  // What a person may pay or be paid in a day (CBN tiered KYC). ID: NIN or BVN. BOTH: NIN and BVN.
  limits: { PHONE: 50_000, ID: 50_000, BOTH: 200_000, BUSINESS: 20_000_000 },
  fees: { gatewayRate: 0.025, flat: 150, min: 250, cap: 5000, cleerServiceRate: 0, cashback: { SILVER: 0.10, GOLD: 0.25 } },
  inspection: { standardMs: 24 * H, perishableMs: 2 * H, goldMs: 12 * H, milestoneSilenceMs: 72 * H },
  disputes: { responseMs: 48 * H, decisionMs: 72 * H },
  payouts: { newBankHoldMs: 1 * H, changedBankHoldMs: 24 * H, nameMatchMin: 0.85 },
  mutualCancelReviewAbove: 50_000,
  cancellation: { acceptMs: 72 * H, payAfterAcceptMs: 48 * H, requestReplyMs: 24 * H, defaultDeliveryDays: 5, deliveryGraceMs: 48 * H, reviewAbove: 50_000 },
  referral: { reward: 1_000, minTransaction: 10_000, friendDiscount: 500 },
  diaspora: { bankCheckAmount: 50 },
  walletEnabled: false,
});

const goldOrAbove = lvl => lvl === 'GOLD' || lvl === 'PLATINUM';

export function inspectionWindowMs({ deliveryMethod, isPerishable = false, sellerLevel } = {}) {
  if (deliveryMethod === 'MEETUP') return 0;
  const base = goldOrAbove(sellerLevel) ? RULES.inspection.goldMs : RULES.inspection.standardMs;
  return isPerishable ? Math.min(base, RULES.inspection.perishableMs) : base;
}

export function reminderPoints(windowMs) {
  if (windowMs <= RULES.inspection.perishableMs) return [{ key: '1h', leftMs: H }, { key: '15m', leftMs: 15 * 60_000 }];
  return [{ key: '12h', leftMs: 12 * H }, { key: '4h', leftMs: 4 * H }, { key: '1h', leftMs: H }].filter(r => r.leftMs < windowMs);
}

/** calm > ½ · soon ½→⅙ · urgent < ⅙ */
export function urgencyPhase(leftMs, windowMs, paused = false) {
  if (paused) return 'paused';
  if (!(leftMs > 0)) return 'closed';
  const w = windowMs > 0 ? windowMs : RULES.inspection.standardMs;
  if (leftMs > w / 2) return 'calm';
  if (leftMs > w / 6) return 'soon';
  return 'urgent';
}

export const gatewayFee = amount => amount > 0 ? Math.min(RULES.fees.cap, Math.max(RULES.fees.min, Math.round((amount * RULES.fees.gatewayRate + RULES.fees.flat) * 100) / 100)) : 0;

// ---------------- v7 · cancellation fee policy (mirror of amplify/functions/shared/rules.ts) ----------------
export const FEE_POLICY = Object.freeze({
  RETAINER_EXPIRED:    { feeToBuyer: true,  recoverFromSeller: false, label: 'Retainer month ended' },
  BOOKING_EXPIRED:     { feeToBuyer: true,  recoverFromSeller: false, label: 'Appointment already started' },
  STOCK_UNAVAILABLE:   { feeToBuyer: true,  recoverFromSeller: false, label: 'Item sold out' },
  UNPAID:              { feeToBuyer: false, recoverFromSeller: false, label: 'Cancelled before payment' },
  PAY_EXPIRED:         { feeToBuyer: false, recoverFromSeller: false, label: 'Not paid in time' },
  NOT_ACCEPTED:        { feeToBuyer: true,  recoverFromSeller: false, label: 'Seller didn’t accept in time' },
  BUYER_BEFORE_ACCEPT: { feeToBuyer: false, recoverFromSeller: false, label: 'You cancelled before the seller accepted' },
  SELLER_DECLINED:     { feeToBuyer: true,  recoverFromSeller: false, label: 'Seller declined' },
  MUTUAL:              { feeToBuyer: false, recoverFromSeller: false, label: 'Cancelled by agreement' },
  SELLER_CANCEL:       { feeToBuyer: true,  recoverFromSeller: true,  label: 'Seller cancelled' },
  SELLER_NO_DELIVERY:  { feeToBuyer: true,  recoverFromSeller: true,  label: 'Seller didn’t deliver' },
  DISPUTE_BUYER:       { feeToBuyer: true,  recoverFromSeller: true,  label: 'Dispute decided for the buyer' },
  PROHIBITED:          { feeToBuyer: true,  recoverFromSeller: true,  label: 'Prohibited item' },
  PARCEL_LOST:         { feeToBuyer: false, recoverFromSeller: false, label: 'Parcel lost by the courier' },
  CUSTOMER_NO_SHOW:    { feeToBuyer: false, recoverFromSeller: false, label: 'Not collected' },
  BUYER_REFUSED:       { feeToBuyer: false, recoverFromSeller: false, label: 'Refused at the door' },
  TRIP_NOT_MADE:       { feeToBuyer: true,  recoverFromSeller: false, label: 'Second trip not made' },
  ADMIN:               { feeToBuyer: false, recoverFromSeller: false, label: 'Refund by Cleer' },
});

export function refundBreakdown({ paid, gatewayFee, reason, feeWaived = false, adminFeeToBuyer = false, adminRecover = false }) {
  const pol = FEE_POLICY[reason];
  const feeToBuyer = reason === 'ADMIN' ? !!adminFeeToBuyer : pol.feeToBuyer;
  const recover = reason === 'ADMIN' ? !!adminRecover : pol.recoverFromSeller;
  const fee = feeWaived ? 0 : Math.max(0, Math.round(gatewayFee * 100) / 100);
  const refund = Math.max(0, Math.round((feeToBuyer ? paid : paid - fee) * 100) / 100);
  return { refund, feeKept: feeToBuyer ? 0 : fee, feeToBuyer, recoverFromSeller: recover ? fee : 0, label: pol.label };
}

/** What the paid amount is, by who bears the fee (SENDER = buyer pays amount + fee). */
export function paidByBuyer(amount, feeBearer = 'SENDER') {
  const fee = Math.round(amount * RULES.fees.gatewayRate * 100) / 100;
  return { fee, paid: amount + (feeBearer === 'SENDER' ? fee : feeBearer === 'SPLIT' ? fee / 2 : 0) };
}
