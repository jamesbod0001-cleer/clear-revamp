import { RULES, gatewayFeeFor } from './rules';
import { dropUnpaidWaiver } from './promo-use';

/**
 * Two pricing proposals, built and tested but switched off (RULES.proposals). With both off nothing here changes a
 * price: the payment guard is exactly `dropUnpaidWaiver`, and levels stay as shared/trust.ts computes them.
 *
 * Fee-2-Checkout ("Free · deal 3 of your first 5"): a buyer's first few deals carry no Cleer fee. The choice is made
 * at the moment of paying, by claiming one of the buyer's numbered free slots (FREEDEAL|buyer|1..N) in the claims
 * table, so two payments at once can't both take the last slot, and the same deal always keeps the same slot. A slot
 * taken by a deal that was never paid and has since been cancelled or expired is given to the next deal. The waiver
 * then rides on the deal's existing `feeWaived` flag, which payouts, refunds and receipts already honour.
 */
/** The proposals' settings, widened so a test (or the owner) can switch them on. */
export type ProposalRules = {
  firstDealsFree: { on: boolean; deals: number; maxFeePerDeal: number };
  levelPerks: {
    on: boolean; minDeal: number; samePersonPerYear: number;
    levels: readonly { level: string; deals: number; trust: number; feeBackPerMonth: number; earlyPayout: boolean; lowerFeeRate: number | null; sameDayPayout: boolean }[];
  };
};
const P: ProposalRules = RULES.proposals;
const UNPAID = ['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING'];
const DEAD = ['CANCELLED', 'EXPIRED', 'DECLINED'];
type Row = Record<string, any>;

export const firstDealsFreeOn = (rules = P) => !!rules.firstDealsFree.on;
export const slotId = (buyerId: string, k: number) => `FREEDEAL|${buyerId}|${k}`;
const slotOwner = (agreementId: string) => `freedeal:${agreementId}`;

/** Whether this deal's fee is small enough for the offer: the whole payment fee, up to the cap. */
export function feeFreeEligible(amount: number, rules = P): boolean {
  return gatewayFeeFor(Number(amount)) <= rules.firstDealsFree.maxFeePerDeal;
}

/**
 * Which of the buyer's free deals this one is (1-based), claiming a slot if it needs one; null when they've used them
 * all. Read-only callers pass `claim: false` to see what a payment would get, for the checkout line.
 */
export async function freeDealSlot(client: any, buyerId: string, agreementId: string, opts: { claim: boolean; rules?: ProposalRules } = { claim: true }): Promise<number | null> {
  const rules = opts.rules ?? P;
  const n = rules.firstDealsFree.deals;
  let firstOpen: number | null = null;
  for (let k = 1; k <= n; k++) {
    const id = slotId(buyerId, k);
    const { data: slot } = await client.models.IdentityClaim.get({ id });
    if (slot?.userId === slotOwner(agreementId)) return k;
    let open = !slot;
    if (slot && !open) {
      const other = String(slot.userId ?? '').replace(/^freedeal:/, '');
      const { data: deal } = await client.models.Agreement.get({ id: other });
      open = !deal || (!deal.fundedAt && DEAD.includes(String(deal.status ?? '')));
    }
    if (!open) continue;
    if (!opts.claim) { firstOpen ??= k; continue; }
    const now = new Date().toISOString();
    const made = slot
      ? await client.models.IdentityClaim.update({ id, userId: slotOwner(agreementId), createdAt: now })
      : await client.models.IdentityClaim.create({ id, userId: slotOwner(agreementId), createdAt: now });
    if (!made?.errors?.length && made?.data) return k;
    // Someone took it first: read it again and go on.
    const { data: again } = await client.models.IdentityClaim.get({ id });
    if (again?.userId === slotOwner(agreementId)) return k;
  }
  return opts.claim ? null : firstOpen;
}

/**
 * The payment guard. Off: any waiver left on an unpaid deal comes off (as before). On: an unpaid deal is fee-free when
 * its buyer still has a free deal and its fee is within the cap, and charged in full otherwise.
 */
export async function settleFeeOffer<T extends { id: string; feeWaived?: boolean | null; status?: string | null; amount?: number | null; senderId?: string | null }>(client: any, a: T, rules = P): Promise<T> {
  if (!firstDealsFreeOn(rules) || !a || !UNPAID.includes(String(a.status ?? '')) || !a.senderId) return dropUnpaidWaiver(client, a);
  const free = feeFreeEligible(Number(a.amount ?? 0), rules) && (await freeDealSlot(client, String(a.senderId), a.id, { claim: true, rules })) !== null;
  if (!!a.feeWaived === free) return a;
  const { data, errors } = await client.models.Agreement.update({ id: a.id, feeWaived: free });
  if (errors?.length || !data) throw new Error('WAIVER_CHECK_FAILED');
  return { ...a, feeWaived: free };
}

/** For the checkout line: "Free · deal 3 of your first 5", or null when the offer is off or used up. */
export async function feeOfferFor(client: any, a: { id: string; amount?: number | null; senderId?: string | null; status?: string | null }, rules = P) {
  if (!firstDealsFreeOn(rules) || !a?.senderId || !UNPAID.includes(String(a.status ?? '')) || !feeFreeEligible(Number(a.amount ?? 0), rules)) return null;
  const k = await freeDealSlot(client, String(a.senderId), a.id, { claim: false, rules });
  return k === null ? null : { dealNo: k, of: rules.firstDealsFree.deals };
}

/**
 * Back-5-Level, as proposed: the highest level whose deals and Trust Score are both met. `deals` counts deals finished
 * with no dispute lost, buying and selling both, leaving out small ones and repeat deals with one person (see
 * countingDeals). Null below the first level ("where everyone starts"). Only used when the proposal is on.
 */
export function proposedLevel(deals: number, trust: number | null | undefined, rules = P) {
  let best: ProposalRules['levelPerks']['levels'][number] | null = null;
  for (const l of rules.levelPerks.levels) if (deals >= l.deals && (trust ?? 0) >= l.trust) best = l;
  return best;
}

/** The next level and what's left to reach it, for "2 more deals to Gold". */
export function nextProposedLevel(deals: number, trust: number | null | undefined, rules = P) {
  const cur = proposedLevel(deals, trust, rules);
  const i = cur ? rules.levelPerks.levels.indexOf(cur) + 1 : 0;
  const next = rules.levelPerks.levels[i];
  if (!next) return null;
  return { level: next.level, dealsLeft: Math.max(0, next.deals - deals), trustNeeded: next.trust, trustMet: (trust ?? 0) >= next.trust };
}

/**
 * The deals that count toward a level: finished (RELEASED), not one of `lostDealIds` (disputes this person lost), at
 * least `minDeal`,
 * and no more than `samePersonPerYear` a year with the same other person.
 */
export function countingDeals(userId: string, deals: Row[], lostDealIds: ReadonlySet<string> = new Set(), rules = P): number {
  const perPair = new Map<string, number>();
  let n = 0;
  const sorted = [...deals].sort((x, y) => String(x.createdAt).localeCompare(String(y.createdAt)));
  for (const d of sorted) {
    if (d.status !== 'RELEASED' || Number(d.amount) < rules.levelPerks.minDeal) continue;
    if (lostDealIds.has(String(d.id))) continue;
    const other = d.senderId === userId ? d.recipientId : d.senderId;
    const key = `${other}|${String(d.createdAt).slice(0, 4)}`;
    const seen = perPair.get(key) ?? 0;
    if (seen >= rules.levelPerks.samePersonPerYear) continue;
    perPair.set(key, seen + 1);
    n++;
  }
  return n;
}

/**
 * Silver's perk: the payment fee back on `feeBackPerMonth` deals a month. Returns the fee to give back on this deal,
 * given how many deals already had it back this calendar month (Lagos time is close enough to UTC for a month edge).
 */
export function monthlyFeeBack(level: string | null | undefined, feePaid: number, usedThisMonth: number, rules = P): number {
  if (!rules.levelPerks.on || feePaid <= 0) return 0;
  const l = rules.levelPerks.levels.find(x => x.level === level);
  if (!l || usedThisMonth >= l.feeBackPerMonth) return 0;
  return Math.round(feePaid * 100) / 100;
}
