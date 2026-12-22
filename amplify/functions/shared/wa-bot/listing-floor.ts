import { RULES } from '../rules';

/**
 * The seller's lowest price for one shop item (prototype v2, Sell on WhatsApp: "Ava will not sell below ₦22,000").
 * Kept in its own small model (ListingFloor, owner-read only), never on the public Listing row, so a buyer can't see it.
 * The app sets it through storefront-action setListingFloor; the WhatsApp assistant reads it with listingFloor().
 *
 * A floor is a whole-naira amount from the app's listing minimum up to the item's price now (a running price drop
 * counts). No floor means Ava agrees no price below the listed one herself: every offer goes to the seller.
 */
type Row = Record<string, any>;
const ID = /^[A-Za-z0-9-]{1,100}$/;

/** The price a buyer is shown now: a running price drop, or the listed price. */
export function livePrice(l: Row, now = Date.now()): number | null {
  if (l.priceKind === 'QUOTE' || typeof l.price !== 'number' || !Number.isFinite(l.price) || l.price <= 0) return null;
  const drop = l.priceDropAmount;
  return typeof drop === 'number' && drop >= 100 && drop < l.price && Date.parse(l.priceDropEndsAt) > now ? drop : l.price;
}

/** Why this floor can't be kept for an item at `price`, or '' when it can. */
export function floorProblem(floor: unknown, price: number | null): string {
  if (price == null) return 'This item has no fixed price, so it can’t have a lowest price.';
  if (typeof floor !== 'number' || !Number.isFinite(floor) || !Number.isInteger(floor)) return 'Enter the lowest price in whole naira.';
  if (floor < RULES.orders.listingMinPrice) return `The lowest price must be at least ₦${RULES.orders.listingMinPrice.toLocaleString('en-NG')}.`;
  if (floor > price) return 'The lowest price can’t be more than the item’s price.';
  return '';
}

/**
 * The seller's lowest price for this item, or null when none is set. If the seller has since lowered the item's price
 * below it, the floor is higher than the price: an offer is then never agreed below the price either.
 */
export async function listingFloor(client: any, listingId: string): Promise<number | null> {
  if (typeof listingId !== 'string' || !ID.test(listingId)) return null;
  const r = await client.models.ListingFloor.get({ listingId });
  const row = r?.data;
  if (r?.errors?.length || !row || row.listingId !== listingId || typeof row.floor !== 'number' || !Number.isFinite(row.floor) || row.floor <= 0) return null;
  return row.floor;
}

/** Every lowest price set in one shop, by listing id (the seller's own screens). */
export async function listingFloors(client: any, storefrontId: string): Promise<Record<string, number>> {
  const out: Record<string, number> = {};
  let nextToken: string | undefined;
  for (let i = 0; i < 5; i++) {
    const r = await client.models.ListingFloor.listingFloorsByStorefront({ storefrontId }, { limit: 200, nextToken });
    if (r?.errors?.length) throw new Error('READ_FAILED');
    for (const row of r?.data ?? []) {
      if (row?.storefrontId === storefrontId && typeof row.listingId === 'string' && typeof row.floor === 'number' && row.floor > 0) out[row.listingId] = row.floor;
    }
    nextToken = r?.nextToken ?? undefined;
    if (!nextToken) break;
  }
  return out;
}

const refuse = (code: string, message: string): never => { const e = new Error(`${code}|${message}`); e.name = code; throw e; };

/**
 * Sets (or with null, clears) the lowest price of one of the owner's own items. Refused with "CODE|message" as the
 * app's other shop actions are. Returns the floor kept.
 */
export async function setListingFloor(client: any, ownerId: string, listingId: unknown, floor: unknown, now = Date.now()): Promise<number | null> {
  if (typeof listingId !== 'string' || !ID.test(listingId)) refuse('NOT_FOUND', 'That item is no longer in your shop.');
  const { data: l } = await client.models.Listing.get({ id: listingId });
  if (!l || l.ownerId !== ownerId || l.active === false) refuse('NOT_FOUND', 'That item is no longer in your shop.');
  if (Array.isArray(l.bundleItems) && l.bundleItems.length) refuse('INVALID_FLOOR', 'A bundle takes its price from its items, so it can’t have a lowest price.');
  const { data: old } = await client.models.ListingFloor.get({ listingId });
  if (floor == null) {
    if (old) {
      const d = await client.models.ListingFloor.delete({ listingId });
      if (d?.errors?.length) refuse('SAVE_FAILED', 'We could not save that. Please try again.');
    }
    return null;
  }
  const problem = floorProblem(floor, livePrice(l, now));
  if (problem) refuse('INVALID_FLOOR', problem);
  const input = { listingId: l.id, storefrontId: l.storefrontId, ownerId, floor: floor as number };
  const w = old ? await client.models.ListingFloor.update(input) : await client.models.ListingFloor.create(input);
  if (w?.errors?.length || !w?.data) refuse('SAVE_FAILED', 'We could not save that. Please try again.');
  return floor as number;
}

/**
 * The lowest price Ava may agree on her own: the seller's lowest price, but never more off the price buyers see than
 * the seller's biggest discount (Ava settings). The stricter of the two wins. No lowest price: Ava agrees nothing.
 */
export function avaLowest(floor: number | null | undefined, listPrice: number, maxDiscountPct: number | null | undefined): number | null {
  if (typeof floor !== 'number' || !(floor > 0)) return null;
  const pct = typeof maxDiscountPct === 'number' && maxDiscountPct >= 0 && maxDiscountPct < 100 ? maxDiscountPct : null;
  return pct == null ? floor : Math.max(floor, Math.ceil(listPrice * (100 - pct) / 100));
}
