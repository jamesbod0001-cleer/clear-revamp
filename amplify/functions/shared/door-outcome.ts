/**
 * What the buyer decides at the door, with the rider (or courier) in front of them:
 *  - "What arrived?": accept only some of the items on an order of 2 or more of the same listing (acceptPart).
 *  - Refuse the parcel, with a reason (refuseParcel).
 *
 * Neither writes a new money path. Both end in states the existing settlement already pays out:
 *  - A part accept and a refusal the buyer chose (when the seller carried it themselves) become a release with a
 *    statusReason the payout sweeper reads (process-payouts, as for a dispute SPLIT): the seller is paid their share,
 *    the rest goes back to the buyer through the same partial refund (REF-<id>-SPLIT).
 *  - Any other refusal the buyer chose is an ordinary cancellation (cancelReason BUYER_REFUSED, process-refund).
 *  - A refusal that blames the seller holds the money and goes to a dispute (dispute-action), never an instant refund.
 *
 * Owner decisions (Dec 2026):
 *  - Part accept: the seller gets the accepted items' price plus the delivery fee; the missing items' price comes back
 *    to the buyer's bank at once. The Cleer fee follows the dispute split: it is kept, and the seller's share of it is
 *    on the whole deal.
 *  - Refusal: the seller's fault (wrong item, damaged, not as described, more than 24 hours late) gives the buyer
 *    everything back, delivery included, but only through a dispute (or the seller agreeing in it). Delivery already
 *    paid to a rider is paid by Cleer (CEO, 21 Dec 2026; recordCleerCoveredDelivery). The buyer's choice (changed mind, not home after two tries, no reason) keeps the delivery fee out of the
 *    refund, and only when a rider or courier actually picked the parcel up.
 * Mirrored for the app in packages/cleer_core/lib/config/cleer_rules.dart (CleerRules.refusal*).
 */
import { fail } from './auth.utils';
import { deliveryFeeOf, itemAmountOf } from './rules';
import { toKobo } from './money';

/** Refusal reasons that are the seller's fault: the buyer is refunded in full, through a dispute. */
export const SELLER_FAULT_REFUSALS = ['WRONG_ITEM', 'DAMAGED', 'NOT_AS_DESCRIBED', 'LATE'] as const;
/** Refusal reasons that are the buyer's own choice: the delivery fee is not refunded once the parcel was picked up. */
export const BUYER_CHOICE_REFUSALS = ['CHANGED_MIND', 'NOT_HOME', 'NO_REASON'] as const;
export type RefusalReason = typeof SELLER_FAULT_REFUSALS[number] | typeof BUYER_CHOICE_REFUSALS[number];
/** "Late" is the seller's fault only this long after the promised delivery time. */
export const LATE_REFUSAL_AFTER_MS = 24 * 3_600_000;
/** How many delivery tries make "not home" a reason the buyer can give. */
export const NOT_HOME_TRIES = 2;

/** How each reason is written on the delivery timeline and in notices. */
export const REFUSAL_LABELS: Record<RefusalReason, string> = {
  WRONG_ITEM: 'wrong item', DAMAGED: 'damaged', NOT_AS_DESCRIBED: 'not as described', LATE: 'more than 24 hours late',
  CHANGED_MIND: 'changed their mind', NOT_HOME: 'not home after two delivery tries', NO_REASON: 'no reason given',
};

export const isSellerFault =(r: unknown): r is typeof SELLER_FAULT_REFUSALS[number] => (SELLER_FAULT_REFUSALS as readonly unknown[]).includes(r);
export const isBuyerChoice = (r: unknown): r is typeof BUYER_CHOICE_REFUSALS[number] => (BUYER_CHOICE_REFUSALS as readonly unknown[]).includes(r);

// ---------- seller-fault refusal: Cleer pays the delivery ----------
// CEO, 21 Dec 2026: when a parcel refused for the seller's fault ends in a refund, the buyer gets the delivery back too.
// Money already paid to a rider can't be taken back, and nothing is ever billed to a seller's later payouts, so Cleer
// pays it. Each one is written down as a written-off FeeRecovery (DOOR-<deal>) so staff see the cost per seller, and a
// seller who reaches SELLER_FAULT_FLAG_AFTER of them is sent to staff for review.

/** The seller-fault reason a refused parcel left on the deal (its release hold, put back when the dispute closes). */
export function sellerFaultRefusalOf(a: any): typeof SELLER_FAULT_REFUSALS[number] | null {
  const m = /^REFUSED:([A-Z_]+)$/.exec(String(a?.autoReleaseBlockReason ?? ''));
  return m && isSellerFault(m[1]) ? m[1] : null;
}
/** True when this cancelled deal is a seller-fault refusal decided for the buyer: Cleer pays the delivery spent. */
export const cleerCoversDelivery = (a: any): boolean => a?.cancelReason === 'DISPUTE_BUYER' && sellerFaultRefusalOf(a) != null;
/** A seller with this many refused-for-their-fault parcels is sent to staff. */
export const SELLER_FAULT_FLAG_AFTER = 3;
export const doorCoverId = (agreementId: string) => `DOOR-${agreementId}`;

/**
 * Writes down the delivery Cleer paid on one refused parcel, once per deal, and flags the seller on the third. Never
 * throws: the buyer's refund has already gone out and must not be retried for a bookkeeping failure.
 */
export async function recordCleerCoveredDelivery(client: any, a: any, sellerId: string | null | undefined, amount: number, now = new Date().toISOString()): Promise<{ recorded: boolean; count: number; flagged: boolean }> {
  const reason = sellerFaultRefusalOf(a);
  if (!sellerId || !reason || !(amount > 0)) return { recorded: false, count: 0, flagged: false };
  const made = await client.models.FeeRecovery.create({ id: doorCoverId(a.id), sellerId, agreementId: a.id, amount: Math.round(amount * 100) / 100,
    reason: `DOOR_SELLER_FAULT:${reason}`, status: 'WAIVED', waivedById: 'SYSTEM:CLEER_COVERS_DELIVERY', sellerIds: [sellerId], createdAt: now });
  // A fixed id: a second run for the same deal is refused here, and the seller is not counted twice.
  if (made.errors?.length || !made.data) return { recorded: false, count: 0, flagged: false };
  const all: any[] = [];
  let nextToken: string | null | undefined;
  do {
    const r = await client.models.FeeRecovery.feeRecoveriesBySeller({ sellerId }, { limit: 200, nextToken });
    all.push(...(r.data ?? []));
    nextToken = r.nextToken;
  } while (nextToken);
  const mine = all.filter(r => String(r.id ?? '').startsWith('DOOR-'));
  const count = mine.length, total = Math.round(mine.reduce((s, r) => s + Number(r.amount ?? 0), 0) * 100) / 100;
  if (count < SELLER_FAULT_FLAG_AFTER) return { recorded: true, count, flagged: false };
  const id = `SELLER-DOOR-FAULT-${sellerId}`;
  const summary = `Seller has had ${count} parcels refused for their fault (wrong, damaged, not as described or late). Cleer has paid ₦${total.toLocaleString('en-NG')} in delivery for them.`;
  const suggestedAction = 'Look at the rider photos on these deals. If the refusals were fair, warn the seller or pause their shop; if the buyers were wrong, note it on the seller.';
  const flag = await client.models.ExceptionCase.create({ id, kind: 'OTHER', severity: 'MEDIUM', status: 'OPEN', userId: sellerId, agreementId: a.id, summary, suggestedAction, createdAt: now });
  // Already flagged once: bring the same case up to date (and open again) instead of adding another.
  if (flag.errors?.length) await client.models.ExceptionCase.update({ id, status: 'OPEN', agreementId: a.id, summary });
  return { recorded: true, count, flagged: true };
}

/** Whether the promised time is more than 24 hours past. No promised time on the deal: it can't be "late". */
export function lateEnough(deliverBy: unknown, nowMs: number): boolean {
  const t = Date.parse(String(deliverBy ?? ''));
  return Number.isFinite(t) && nowMs - t > LATE_REFUSAL_AFTER_MS;
}

// ---------- part accept ----------

/**
 * The deal's item list, when it has one Cleer can price item by item: a shop order of 2 or more of one listing (each
 * unit the same price). A deal with no list (a typed description, a bundle bought once, a service with a call-out)
 * returns null and the option is not offered.
 */
export function partialAcceptOffer(a: any): { units: number; itemKobo: number; deliveryKobo: number } | null {
  if (!a || a.disbursementType !== 'ONE_TIME' || a.currency !== 'NGN' || a.serviceKind || !a.storefrontListingId) return null;
  const units = Number(a.storefrontQuantity);
  if (!Number.isInteger(units) || units < 2 || units > 100) return null;
  // A shared payout plan is settled share by share; a split would skip it. A service call-out is not per unit.
  if (a.collaboratorPayoutPlan || a.bookingStartsAt || /call-out/i.test(String(a.description ?? ''))) return null;
  const itemKobo = toKobo(itemAmountOf(a));
  if (!(itemKobo >= units)) return null;
  return { units, itemKobo, deliveryKobo: toKobo(deliveryFeeOf(a)) };
}

/**
 * The money of a part accept, to the kobo. The buyer gets the missing units' share of the item price, rounded down;
 * the seller gets the rest, so the two always add up to the item price exactly.
 */
export function partialSplit(itemKobo: number, units: number, accepted: number): { sellerKobo: number; refundKobo: number } {
  if (!Number.isInteger(itemKobo) || itemKobo < 0) throw new Error('INVALID_AMOUNT');
  if (!Number.isInteger(units) || units < 2) throw new Error('INVALID_UNITS');
  if (!Number.isInteger(accepted) || accepted < 1 || accepted >= units) throw new Error('INVALID_ACCEPTED');
  const refundKobo = Math.floor(itemKobo * (units - accepted) / units);
  return { sellerKobo: itemKobo - refundKobo, refundKobo };
}

/** The statusReason a part accept or a refusal leaves on the deal. It starts "SPLIT:" so every split rule applies. */
export const partStatusReason = (accepted: number, units: number) => `SPLIT:ITEMS:${accepted}/${units}`;
export const refusedStatusReason = (reason: RefusalReason) => `SPLIT:REFUSED:${reason}`;

/** Reads a part accept or refusal back from a statusReason. Anything else (a dispute SPLIT:50, a cancel) is null. */
export function doorSplitOf(statusReason: unknown): { kind: 'ITEMS'; accepted: number; units: number } | { kind: 'REFUSED'; reason: RefusalReason } | null {
  const s = String(statusReason ?? '');
  const items = /^SPLIT:ITEMS:(\d{1,3})\/(\d{1,3})$/.exec(s);
  if (items) {
    const accepted = Number(items[1]), units = Number(items[2]);
    return units >= 2 && accepted >= 1 && accepted < units ? { kind: 'ITEMS', accepted, units } : null;
  }
  const refused = /^SPLIT:REFUSED:([A-Z_]+)$/.exec(s);
  return refused && isBuyerChoice(refused[1]) ? { kind: 'REFUSED', reason: refused[1] } : null;
}

/**
 * The seller's share of the item price (naira) under a part accept or a refusal, or null when the statusReason is
 * neither (the caller then applies its own rule). Delivery is not part of this: it is settled as on any release.
 */
export function doorItemShare(itemNgn: number, statusReason: unknown): number | null {
  const d = doorSplitOf(statusReason);
  if (!d) return null;
  if (d.kind === 'REFUSED') return 0;
  return partialSplit(toKobo(itemNgn), d.units, d.accepted).sellerKobo / 100;
}

/** What the payout's refund row is labelled with. */
export function doorRefundReason(statusReason: unknown): string | undefined {
  const d = doorSplitOf(statusReason);
  if (!d) return undefined;
  return d.kind === 'ITEMS' ? `Items that did not arrive (${d.units - d.accepted} of ${d.units})` : 'Parcel refused at the door';
}

// ---------- part accept: the write ----------

export type AcceptPartDeps = {
  /** Checks the buyer's Cleer PIN (or password, for an account with no PIN yet): the same check as a full release. */
  approve: (sub: string, input: any) => Promise<void>;
  /** When the payout may go: now plus the release pause (and any wait after a password reset). */
  releaseAt: (sub: string) => Promise<string>;
  /** The delivery gate (shared/delivery-rules.ts refusalFor). */
  refusal: (agreement: any, shipment: any) => { code: string; message: string } | null;
  moveShipment: (shipment: any) => Promise<void>;
  event: (shipment: any, note: string) => Promise<void>;
  tell: (userId: string, heading: string, body: string, agreement: any, key: string) => Promise<void>;
  naira: (n: number) => string;
};

/**
 * The buyer accepts [accepted] of the deal's units. Safe to repeat: a second tap (or a retry after a lost answer) with
 * the same count returns the first answer; a different count, a dispute, a cancel or a release that got there first
 * refuses. Only the agreement write moves money, and it is conditional on everything checked here still holding.
 */
export async function acceptPart(client: any, sub: string, input: any, deps: AcceptPartDeps) {
  const accepted = Number(input?.accepted);
  const { data: a } = await client.models.Agreement.get({ id: String(input?.agreementId ?? '') });
  if (!a || a.senderId !== sub) fail('FORBIDDEN', 'Only the buyer can accept the delivery.');
  const offer = partialAcceptOffer(a);
  if (!offer) fail('PART_ACCEPT_UNAVAILABLE', 'This order has no item list, so it can only be accepted whole or reported.');
  const reason = partStatusReason(accepted, offer!.units);
  // Already done with the same choice: the same answer, nothing moves twice.
  if (a.status === 'PROCESSING_RELEASE' && a.statusReason === reason) return { ok: true, repeated: true, ...partFigures(offer!, accepted) };
  if (!Number.isInteger(accepted) || accepted < 1 || accepted >= offer!.units) fail('INVALID_REQUEST', 'Tick the items that arrived: at least one, and not all of them.');
  if (!['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(a.status)) {
    fail(a.status === 'DISPUTED' ? 'DISPUTED' : 'TOO_LATE', a.status === 'DISPUTED' ? 'This order is in dispute. Cleer will decide it.' : 'This order has already been settled.');
  }
  if (a.activeDisputeId || a.pendingDispute) fail('DISPUTED', 'This order is in dispute. Cleer will decide it.');
  if (['PENDING', 'REVIEW'].includes(a.cancelRequestStatus ?? '')) fail('CANCEL_PENDING', 'A cancellation is waiting on this order. Settle that first.');
  const shipment = a.activeShipmentId ? (await client.models.Shipment.get({ id: a.activeShipmentId })).data : null;
  const refused = deps.refusal(a, shipment);
  if (refused) fail(refused.code, refused.message);
  await deps.approve(sub, input);
  const { sellerKobo, refundKobo } = partialSplit(offer!.itemKobo, offer!.units, accepted);
  const releaseEligibleAt = await deps.releaseAt(sub);
  // One conditional write: the same status, no dispute or cancel request appeared, and no other split was set.
  // A stored NULL still "exists" for DynamoDB, so missing or null both count as none.
  const none = (f: string) => ({ or: [{ [f]: { attributeExists: false } }, { [f]: { attributeType: '_null' } }] });
  const condition = { and: [
    { status: { eq: a.status } }, none('activeDisputeId'), none('pendingDispute'),
    { or: [none('cancelRequestStatus'), { and: [{ cancelRequestStatus: { ne: 'PENDING' } }, { cancelRequestStatus: { ne: 'REVIEW' } }] }] },
  ] };
  const result = await client.graphql({
    query: 'mutation AcceptPart($input: UpdateAgreementInput!, $condition: ModelAgreementConditionInput) { updateAgreement(input: $input, condition: $condition) { id status } }',
    variables: { input: { id: a.id, status: 'PROCESSING_RELEASE', statusReason: reason, releaseEligibleAt, lastUpdatedBy: sub }, condition },
  }).catch(() => null);
  if (!result || result.errors?.length || !result.data?.updateAgreement) {
    const latest = (await client.models.Agreement.get({ id: a.id })).data;
    if (latest?.status === 'PROCESSING_RELEASE' && latest.statusReason === reason) return { ok: true, repeated: true, ...partFigures(offer!, accepted) };
    fail('CHANGED', 'This order just changed. Pull to refresh.');
  }
  // The delivery is finished either way; a failure here never undoes the decision above.
  if (shipment) {
    await deps.moveShipment(shipment).catch(() => undefined);
    await deps.event(shipment, `Accepted ${accepted} of ${offer!.units} items`).catch(() => undefined);
  }
  const seller = sellerKobo / 100, back = refundKobo / 100, missing = offer!.units - accepted;
  if (a.recipientId) await deps.tell(a.recipientId, 'Buyer accepted part of the order',
    `The buyer accepted ${accepted} of ${offer!.units} items. You get ${deps.naira(seller)} for them${offer!.deliveryKobo > 0 ? ' plus the delivery fee' : ''}. ${deps.naira(back)} for the ${missing} missing ${missing === 1 ? 'item goes' : 'items go'} back to the buyer. Your payout goes after a short pause; report a problem before then if this is wrong.`,
    a, `part-accept-${a.id}`).catch(() => undefined);
  await deps.tell(sub, 'Part of your order accepted',
    `${deps.naira(back)} for the ${missing} missing ${missing === 1 ? 'item is' : 'items are'} coming back to your bank. The seller is paid for the rest.`, a, `part-accept-buyer-${a.id}`).catch(() => undefined);
  return { ok: true, ...partFigures(offer!, accepted) };
}

function partFigures(offer: { units: number; itemKobo: number }, accepted: number) {
  const { sellerKobo, refundKobo } = partialSplit(offer.itemKobo, offer.units, accepted);
  return { accepted, units: offer.units, sellerItems: sellerKobo / 100, refund: refundKobo / 100 };
}

/** For the delivery screen and the deal page: the item list to tick, and a split already made. */
export function doorView(a: any) {
  const offer = partialAcceptOffer(a);
  const d = doorSplitOf(a?.statusReason);
  const split = d?.kind === 'ITEMS' && offer ? { ...partFigures(offer, d.accepted) } : null;
  return {
    partOffer: offer ? { units: offer.units, itemTotal: offer.itemKobo / 100, deliveryFee: offer.deliveryKobo / 100 } : null,
    partSplit: split,
    refusedFor: d?.kind === 'REFUSED' ? d.reason : null,
    // What a refusal the buyer chose keeps out of their refund: the delivery fee paid with the item.
    refusalDeliveryFee: a ? deliveryFeeOf(a) : 0,
  };
}
