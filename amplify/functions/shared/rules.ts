// v6 · single source of truth for product rules (backend).
// Mirror: packages/cleer_core/lib/config/cleer_rules.dart and web/src/rules.js.

const H = 3_600_000;

export const RULES = {
  limits: { PHONE: 10_000, NIN: 1_000_000, BUSINESS: 20_000_000 },
  fees: { gatewayRate: 0.02, cleerServiceRate: 0, cashback: { SILVER: 0.10, GOLD: 0.25 } },
  inspection: { standardMs: 24 * H, perishableMs: 2 * H, goldMs: 12 * H, milestoneSilenceMs: 72 * H },
  disputes: { responseMs: 48 * H, decisionMs: 72 * H },
  payouts: { newBankHoldMs: 24 * H, nameMatchMin: 0.85 },
  mutualCancelReviewAbove: 50_000,
  // v7 · cancellation & refunds
  cancellation: {
    acceptMs: 72 * H,            // seller must accept a buyer-created agreement within 72h
    payAfterAcceptMs: 48 * H,    // buyer must pay within 48h of the seller accepting
    requestReplyMs: 24 * H,      // other side answers a cancel request within 24h, else → dispute
    defaultDeliveryDays: 5,      // when no delivery date was agreed
    deliveryGraceMs: 48 * H,     // after the delivery date, before the buyer can cancel alone
    reviewAbove: 50_000,         // agreed cancellations above this go to the admin review queue
  },
  referral: { reward: 1_000, minTransaction: 10_000, friendDiscount: 500 },
  guarantee: { capPerDeal: 2_000_000 },
  // Win-back: someone with a completed deal who has been quiet for a month gets one fee-free deal, at most once a quarter.
  winback: { quietDays: 30, maxAmount: 50_000, validDays: 14 },
  diaspora: { bankCheckAmount: 50 },
  support: { maxMessagesPerDay: 50 },
  walletEnabled: false,
} as const;

export type LevelName = 'BRONZE' | 'SILVER' | 'GOLD' | 'PLATINUM' | string | null | undefined;
const goldOrAbove = (lvl: LevelName) => lvl === 'GOLD' || lvl === 'PLATINUM';

/** 0 = release now (meetup). Perishables are capped at 2h, even for Gold sellers. */
export function inspectionWindowMs(p: { deliveryMethod?: string | null; isPerishable?: boolean | null; sellerLevel?: LevelName }): number {
  if (p.deliveryMethod === 'MEETUP') return 0;
  const base = goldOrAbove(p.sellerLevel) ? RULES.inspection.goldMs : RULES.inspection.standardMs;
  return p.isPerishable ? Math.min(base, RULES.inspection.perishableMs) : base;
}

/** Reminder points as time LEFT. Keys are stored in Agreement.remindersSent so each fires once. */
export function reminderPoints(windowMs: number): { key: string; leftMs: number; label: string }[] {
  if (windowMs <= RULES.inspection.perishableMs) return [
    { key: '1h', leftMs: 1 * H, label: '1 hour' },
    { key: '15m', leftMs: 15 * 60_000, label: '15 minutes' },
  ];
  return [
    { key: '12h', leftMs: 12 * H, label: '12 hours' },
    { key: '4h', leftMs: 4 * H, label: '4 hours' },
    { key: '1h', leftMs: 1 * H, label: '1 hour' },
  ].filter(r => r.leftMs < windowMs);
}

export const humanWindow = (ms: number) => ms >= H ? `${Math.round(ms / H)}h` : `${Math.round(ms / 60_000)} minutes`;

// ---------------- v7 · cancellation fee policy ----------------
/** Why an agreement was cancelled. Stored on Agreement.cancelReason (server-written only). */
export type CancelReason =
  | 'RETAINER_EXPIRED'    // this month's verified payment arrived after the month ended
  | 'BOOKING_EXPIRED'     // payment confirmed after its appointment had started
  | 'STOCK_UNAVAILABLE'   // a paid order lost the race for available stock
  | 'UNPAID'               // cancelled before any money moved
  | 'PAY_EXPIRED'          // seller accepted, buyer didn't pay within 48h
  | 'NOT_ACCEPTED'         // seller never accepted (legacy: buyer had already paid)
  | 'BUYER_BEFORE_ACCEPT'  // legacy: buyer paid, then cancelled before the seller accepted
  | 'SELLER_DECLINED'      // legacy: buyer paid, seller declined
  | 'MUTUAL'               // buyer asked, seller agreed after payment (buyer's choice → fee kept)
  | 'SELLER_CANCEL'        // seller asked, buyer agreed after payment (buyer not at fault → full refund, fee recovered from seller)
  | 'SELLER_NO_DELIVERY'   // seller missed the delivery date + 48h; buyer cancelled
  | 'DISPUTE_BUYER'        // dispute decided for the buyer
  | 'PROHIBITED'           // banned item listed by the seller
  | 'ADMIN';               // manual admin refund (admin chooses fee handling)

/**
 * The Flutterwave payment fee is never returned to Cleer. Who carries it:
 *  - buyer's own choice → buyer (refund = paid − fee)
 *  - seller at fault    → Cleer refunds the fee to the buyer and recovers it from the seller's next payout
 *  - seller never committed (legacy pay-first flow) → Cleer absorbs it
 */
export const FEE_POLICY: Record<CancelReason, { feeToBuyer: boolean; recoverFromSeller: boolean; label: string }> = {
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
  ADMIN:               { feeToBuyer: false, recoverFromSeller: false, label: 'Refund by Cleer' },
};

/** Refund maths, shared by process-refund, the app preview and the admin console. */
export function refundBreakdown(p: { paid: number; gatewayFee: number; reason: CancelReason; feeWaived?: boolean | null; adminFeeToBuyer?: boolean | null; adminRecover?: boolean | null }) {
  const pol = FEE_POLICY[p.reason];
  const feeToBuyer = p.reason === 'ADMIN' ? !!p.adminFeeToBuyer : pol.feeToBuyer;
  const recover = p.reason === 'ADMIN' ? !!p.adminRecover : pol.recoverFromSeller;
  const fee = p.feeWaived ? 0 : Math.max(0, Math.round(p.gatewayFee * 100) / 100);
  const refund = Math.max(0, Math.round((feeToBuyer ? p.paid : p.paid - fee) * 100) / 100);
  return { refund, feeKept: feeToBuyer ? 0 : fee, feeToBuyer, recoverFromSeller: recover ? fee : 0, label: pol.label };
}

export const gatewayFeeFor = (amount: number) => Math.round(amount * RULES.fees.gatewayRate * 100) / 100;

/** The win-back promo this person qualifies for right now, or null. Pure, so the rule can be tested. */
export function winbackOffer(me: { id?: string | null; completedCount?: number | null; lastDealAt?: string | null; updatedAt?: string | null }, now: string) {
  const last = me.lastDealAt ?? me.updatedAt;
  if (!me.id || (me.completedCount ?? 0) < 1 || !last) return null;
  if (Date.parse(now) - Date.parse(last) < RULES.winback.quietDays * 86_400_000) return null;
  const d = new Date(now);
  return {
    id: `WINBACK-${me.id}-${d.getUTCFullYear()}Q${Math.floor(d.getUTCMonth() / 3) + 1}`,
    label: 'Your next transaction is fee-free',
    maxAmount: RULES.winback.maxAmount,
    expiresAt: new Date(Date.parse(now) + RULES.winback.validDays * 86_400_000).toISOString(),
  };
}

/** How much to give back to the buyer of a fee-free deal who paid above the deal amount. Capped at 1.5x the fee. */
export function waivedFeeRefund(agreement: { feeWaived?: boolean | null; amount: number }, paidAmount: unknown): number {
  if (!agreement.feeWaived) return 0;
  const over = Math.round((Number(paidAmount) - Number(agreement.amount)) * 100) / 100;
  if (!Number.isFinite(over) || over <= 0) return 0;
  return Math.min(over, Math.round(gatewayFeeFor(agreement.amount) * 1.5 * 100) / 100);
}

/** Paid boost in Find a product. Paid from the rewards balance; at most this many sponsored results per search. */
export const BOOST = { price: 2000, days: 7, maxPerSearch: 2 } as const;
