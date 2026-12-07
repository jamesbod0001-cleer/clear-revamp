// v6 · single source of truth for product rules (backend).
// Mirror: packages/cleer_core/lib/config/cleer_rules.dart and web/src/rules.js.

const H = 3_600_000;

export const RULES = {
  limits: { PHONE: 10_000, NIN: 1_000_000, BUSINESS: 20_000_000 },
  // internationalCardRate: what Flutterwave charges on a card issued outside Nigeria (confirm on the live account).
  // The buyer pays all of it above the normal fee when they choose to pay with a foreign card.
  // Level cashback is a Cleer-paid perk the owner keeps to attract customers (5 Dec 2026); reward-limits.ts fences it.
  fees: { gatewayRate: 0.02, internationalCardRate: 0.038, cleerServiceRate: 0, cashback: { SILVER: 0.10, GOLD: 0.25 } },
  inspection: { standardMs: 24 * H, perishableMs: 2 * H, goldMs: 12 * H, milestoneSilenceMs: 72 * H },
  disputes: { responseMs: 48 * H, decisionMs: 72 * H },
  payouts: { newBankHoldMs: 24 * H, nameMatchMin: 0.85,
    // What the bank charges to send money out, by the amount sent (Flutterwave's published NGN transfer fees).
    // Taken from the money being sent: the seller's payout, or unused delivery money going back to a buyer.
    sendCost: { tiers: [{ upTo: 5_000, cost: 10 }, { upTo: 50_000, cost: 25 }], above: 50 } },
  mutualCancelReviewAbove: 50_000,
  // v7 · cancellation & refunds
  cancellation: {
    acceptMs: 72 * H,            // seller must accept a buyer-created agreement within 72h
    payAfterAcceptMs: 48 * H,    // buyer must pay within 48h of the seller accepting
    requestReplyMs: 24 * H,      // other side answers a cancel request within 24h, else → dispute
    defaultDeliveryDays: 5,      // when no delivery date was agreed
    deliveryGraceMs: 48 * H,     // after the delivery date, before the buyer can cancel alone
    reviewAbove: 50_000,         // agreed cancellations above this go to the admin review queue
    openLinkAcceptMs: 24 * H,    // a seller confirms the amount a buyer typed on an open payment link
    bankDealAcceptMs: 48 * H,    // pay to a bank account: the named person accepts within this
    priceProposalAnswerMs: 72 * H, // the buyer answers a price the seller proposed
  },
  // After the buyer's own release, the payout waits this long so a mistake can still be reported.
  release: { coolOffMs: 2 * H, extraCheckMs: 24 * H },
  delivery: { quoteHoldMs: 30 * 60_000, riderLinkDays: 7 },
  // A parcel shipped abroad takes longer to arrive and clear customs than one inside Nigeria.
  international: {
    defaultDeliveryDays: 21,
    deliveryGraceMs: 7 * 24 * H,
    inspectionMs: 72 * H,
    payAfterAcceptMs: 72 * H,
    maxDeliveryDays: 90,
  },
  // What a courier usually costs, shown while the buyer types their address. Recent real prices for the route once
  // there are enough of them; until then these typical ranges.
  deliveryEstimate: { minSamples: 5, keep: 30, sameState: [1_500, 3_000] as const, otherState: [3_500, 8_000] as const,
    // When delivery would cost more than this share of the item, the buyer is offered meeting up or picking up instead.
    heavyShare: 0.5 },
  referral: { reward: 1_000, minTransaction: 10_000, friendDiscount: 500 },
  guarantee: { capPerDeal: 2_000_000 },
  diaspora: { bankCheckAmount: 50 },
  support: { maxMessagesPerDay: 50 },
  walletEnabled: false,
} as const;

export type LevelName = 'BRONZE' | 'SILVER' | 'GOLD' | 'PLATINUM' | string | null | undefined;
const goldOrAbove = (lvl: LevelName) => lvl === 'GOLD' || lvl === 'PLATINUM';

/** 0 = release now (meetup). Perishables are capped at 2h, even for Gold sellers. */
export function inspectionWindowMs(p: { deliveryMethod?: string | null; isPerishable?: boolean | null; sellerLevel?: LevelName; abroad?: boolean | null }): number {
  if (p.deliveryMethod === 'MEETUP') return 0;
  // Abroad, the buyer (or the person receiving it) may need longer to collect from customs or a depot and check it.
  if (p.abroad && !p.isPerishable) return RULES.international.inspectionMs;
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
 *  - seller's doing     → Cleer refunds the fee to the buyer and recovers it from the seller's next payout
 *    (cancelled, did not deliver, declined a paid deal, sold an item they no longer had)
 *  - nobody's fault, or the buyer's timing (the seller never answered a pay-first deal; a payment that arrived after
 *    the appointment started or the retainer month ended) → buyer (refund = paid − fee), like the buyer's own cancel
 * Cleer never carries it.
 */
export const FEE_POLICY: Record<CancelReason, { feeToBuyer: boolean; recoverFromSeller: boolean; label: string }> = {
  RETAINER_EXPIRED:    { feeToBuyer: false, recoverFromSeller: false, label: 'Retainer month ended' },
  BOOKING_EXPIRED:     { feeToBuyer: false, recoverFromSeller: false, label: 'Appointment already started' },
  STOCK_UNAVAILABLE:   { feeToBuyer: true,  recoverFromSeller: true,  label: 'Item sold out' },
  UNPAID:              { feeToBuyer: false, recoverFromSeller: false, label: 'Cancelled before payment' },
  PAY_EXPIRED:         { feeToBuyer: false, recoverFromSeller: false, label: 'Not paid in time' },
  NOT_ACCEPTED:        { feeToBuyer: false, recoverFromSeller: false, label: 'Seller didn’t accept in time' },
  BUYER_BEFORE_ACCEPT: { feeToBuyer: false, recoverFromSeller: false, label: 'You cancelled before the seller accepted' },
  SELLER_DECLINED:     { feeToBuyer: true,  recoverFromSeller: true,  label: 'Seller declined' },
  MUTUAL:              { feeToBuyer: false, recoverFromSeller: false, label: 'Cancelled by agreement' },
  SELLER_CANCEL:       { feeToBuyer: true,  recoverFromSeller: true,  label: 'Seller cancelled' },
  SELLER_NO_DELIVERY:  { feeToBuyer: true,  recoverFromSeller: true,  label: 'Seller didn’t deliver' },
  DISPUTE_BUYER:       { feeToBuyer: true,  recoverFromSeller: true,  label: 'Dispute decided for the buyer' },
  PROHIBITED:          { feeToBuyer: true,  recoverFromSeller: true,  label: 'Prohibited item' },
  ADMIN:               { feeToBuyer: false, recoverFromSeller: false, label: 'Refund by Cleer' },
};

type DeliveryMoney = { amount?: number | null; deliveryFee?: number | null; deliveryFeeState?: string | null; deliveryBookedPrice?: number | null };
const kobo2 = (n: number) => Math.round(n * 100) / 100;

/** The courier fee the buyer paid with the item. `Agreement.amount` is the whole escrow and already includes it. */
export function deliveryFeeOf(a: DeliveryMoney): number {
  const fee = Number(a.deliveryFee ?? 0), total = Number(a.amount ?? 0);
  // A courier payment (the buyer's extra, or the seller's own) may be all delivery money; on any other deal a fee as
  // large as the whole amount would leave no item price, so it is treated as a mistake and ignored.
  const allDelivery = (a as any).serviceKind === 'DELIVERY_TOPUP' || (a as any).serviceKind === 'DELIVERY_SELLER';
  return Number.isFinite(fee) && fee > 0 && (fee < total || (allDelivery && fee === total)) ? kobo2(fee) : 0;
}

/** The price of the goods or service alone: what the seller is paid from, and what a dispute split divides. */
export const itemAmountOf = (a: DeliveryMoney): number => kobo2(Number(a.amount ?? 0) - deliveryFeeOf(a));

/** Delivery money already committed to a courier. It is no longer in escrow to hand back, so whoever is at fault pays it. */
export function deliverySpentOf(a: DeliveryMoney): number {
  if (a.deliveryFeeState !== 'BOOKED' && a.deliveryFeeState !== 'SPENT') return 0;
  const fee = deliveryFeeOf(a), booked = Number(a.deliveryBookedPrice);
  // If the courier cost less than the buyer paid, only that much is spent; the rest goes back to the buyer.
  return Number.isFinite(booked) && booked > 0 && booked < fee ? kobo2(booked) : fee;
}

/**
 * Refund maths, shared by process-refund, the app preview and the admin console.
 * `deliverySpent` is courier money already used. The buyer does not get it back unless the seller is at fault,
 * and then the seller owes it: Cleer never carries it.
 * `feeWaived` is only still set on a deal paid under a retired fee-free promo: no fee was collected from anyone, so
 * none is kept back or paid back, and the buyer gets what they paid.
 */
export function refundBreakdown(p: { paid: number; gatewayFee: number; reason: CancelReason; feeWaived?: boolean | null; adminFeeToBuyer?: boolean | null; adminRecover?: boolean | null; deliverySpent?: number | null; buyerCharges?: number | null; creditedBack?: number | null }) {
  const pol = FEE_POLICY[p.reason];
  const feeToBuyer = p.reason === 'ADMIN' ? !!p.adminFeeToBuyer : pol.feeToBuyer;
  const recover = p.reason === 'ADMIN' ? !!p.adminRecover : pol.recoverFromSeller;
  const fee = p.feeWaived ? 0 : Math.max(0, Math.round(p.gatewayFee * 100) / 100);
  const spent = Math.max(0, kobo2(Number(p.deliverySpent ?? 0)));
  const deliveryKept = recover ? 0 : spent;
  // Courier charges staff already put on the buyer (a second attempt, a return) come out of what goes back to them.
  // `creditedBack` is money already handed back outside a refund: on a deal paid under a retired fee-free promo, what
  // the buyer paid above the deal amount went to their rewards balance. It is not paid back a second time.
  const creditedBack = Math.max(0, kobo2(Number(p.creditedBack ?? 0)));
  const beforeCharges = Math.max(0, kobo2((feeToBuyer ? p.paid : p.paid - fee) - deliveryKept - creditedBack));
  const chargesKept = Math.min(beforeCharges, Math.max(0, kobo2(Number(p.buyerCharges ?? 0))));
  const refund = kobo2(beforeCharges - chargesKept);
  return { refund, feeKept: feeToBuyer ? 0 : fee, feeToBuyer, deliveryKept, chargesKept, recoverFromSeller: recover ? kobo2(fee + spent) : 0, label: pol.label };
}

export const gatewayFeeFor = (amount: number) => Math.round(amount * RULES.fees.gatewayRate * 100) / 100;

/** The payment fee a refund is worked out with: what the provider reported, never less than the standard rate. Used by the preview and by the refund itself, so they cannot disagree. */
export const refundGatewayFee = (storedFee: number | null | undefined, amount: number) => Math.max(Number(storedFee ?? 0) || 0, gatewayFeeFor(amount));

/** Paid boost in Find a product. Paid from the rewards balance; at most this many sponsored results per search. */
export const BOOST = { price: 2000, days: 7, maxPerSearch: 2 } as const;

/** A flat send cost set for the payment account (an env value). Null when it is not set, so the tiers apply. */
function flatSendCost(raw: string | undefined): number | null {
  if (raw == null || raw.trim() === '') return null;
  const n = Number(raw);
  return Number.isFinite(n) && n >= 0 && n <= 1000 ? kobo2(n) : null;
}

/** The bank charge by tier for money about to be sent. `flat` (when given) replaces the tiers. */
export function sendCostFor(amountNgn: number, flat: number | null = null): number {
  if (!Number.isFinite(amountNgn) || amountNgn <= 0) return 0;
  if (flat != null) return flat;
  // The bank charges by what is actually sent, which is the amount less the charge itself. So ₦5,005 is sent as
  // ₦4,995 and costs ₦10, not ₦25: nobody is charged a tier the transfer never reached.
  for (const t of RULES.payouts.sendCost.tiers) if (kobo2(amountNgn - t.cost) <= t.upTo) return t.cost;
  return RULES.payouts.sendCost.above;
}

/** The charge that was taken when `sentNgn` is what actually left: the inverse of `sendCostFor`. */
export function sendCostOfSent(sentNgn: number, flat: number | null = null): number {
  if (!Number.isFinite(sentNgn) || sentNgn <= 0) return 0;
  if (flat != null) return flat;
  for (const t of RULES.payouts.sendCost.tiers) if (sentNgn <= t.upTo) return t.cost;
  return RULES.payouts.sendCost.above;
}

/**
 * What it costs to send a payout of `amountNgn` (the seller's money before this charge) to their bank account.
 * The seller pays it: the transfer is the amount less this. PAYOUT_SEND_COST_NGN, when set, is one flat charge that
 * replaces the tiers.
 */
export const payoutSendCost = (amountNgn: number): number => sendCostFor(amountNgn, flatSendCost(process.env.PAYOUT_SEND_COST_NGN));

/** The same charge when unused money goes back to a buyer. REFUND_SEND_COST_NGN, when set, replaces the tiers. */
export const refundSendCost = (amountNgn: number): number => sendCostFor(amountNgn, flatSendCost(process.env.REFUND_SEND_COST_NGN));
/** The charge behind a refund of `sentNgn` that was already worked out, so a later run reads the same figures. */
export const refundSendCostOfSent = (sentNgn: number): number => sendCostOfSent(sentNgn, flatSendCost(process.env.REFUND_SEND_COST_NGN));
