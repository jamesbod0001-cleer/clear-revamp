import { fail } from './auth.utils';
import { toKobo, fromKobo } from './money';
import { cleanPlace, pickupHash, dropoffHash, dropoffArea, sealAddress, verifyPrequote, type PreQuote } from './courier-quote';
import type { Addr } from './providers/courier-provider';

/** A stored address (kept as JSON) back as a clean place, or null if there is none. */
export function storedPlace(raw: unknown): Addr | null {
  if (!raw) return null;
  try { return cleanPlace(typeof raw === 'string' ? JSON.parse(raw) : raw); } catch { return null; }
}

/**
 * A delivery price on the deal that the buyer did not pick themselves may be declined before paying, at no cost:
 *  - nothing is accepted yet (the buyer is still free to take delivery off their own deal);
 *  - the seller chose it while accepting (a courier, their own rider, or a carrier price for a parcel abroad);
 *  - the seller changed it afterwards (a corrected parcel, a new price).
 * A price the buyer picked and the seller simply accepted is the deal both agreed to: it is not declinable.
 */
export function buyerMayDeclineDelivery(a: any): boolean {
  if (!(toKobo(Number(a?.deliveryFee ?? 0)) > 0)) return false;
  if (!a.acceptedAt) return true;
  let q: any = null;
  try { q = typeof a.deliveryQuote === 'string' ? JSON.parse(a.deliveryQuote) : a.deliveryQuote; } catch { /* unreadable: not declinable */ }
  return q?.changedBySeller === true || q?.chosenBy === 'SELLER';
}

export type QuoteContext = { k: PreQuote['k']; id: string; n?: number };

/**
 * Checks a courier price the buyer chose and returns the fields that put it on a deal. Used wherever a deal is
 * created or changed, so the price goes on in the same write as the deal itself: if the price has expired or does not
 * belong to this purchase, nothing is written and the buyer is asked to check prices again.
 *
 * `itemNgn` is the price of the goods alone; the deal's amount becomes item plus delivery.
 */
export function quoteCommitFields(secret: string, token: unknown, e: {
  contexts: QuoteContext[]; buyer: string; seller: string; pickup: Addr | null; itemNgn: number; weightKg?: number;
  /** Who is committing it. A price shown to the seller can only be committed by the seller, and the other way round. */
  by?: 'BUYER' | 'SELLER';
  /** The buyer's address the server holds (deliveryDropoff): required for a price the seller picked. */
  dropoff?: Addr | null;
}) {
  const again = 'Check delivery prices again.';
  const q = verifyPrequote(secret, token);
  const forThis = e.contexts.some(c => q.k === c.k && q.id === c.id && (c.n == null || q.n === c.n));
  if (!forThis || q.b !== e.buyer || q.s !== e.seller) fail('QUOTE_INVALID', again);
  // A price worked out for one item value or parcel cannot be moved to another.
  if (q.val != null && toKobo(q.val) !== toKobo(e.itemNgn)) fail('QUOTE_INVALID', again);
  if (e.weightKg != null && Math.round(q.weightKg * 100) !== Math.round(e.weightKg * 100)) fail('QUOTE_EXPIRED', 'The parcel details changed. ' + again);
  if (!e.pickup || pickupHash(secret, e.pickup) !== q.ph) fail('QUOTE_EXPIRED', 'The seller changed where the item is collected from. ' + again);
  if ((q.by === 'S') !== (e.by === 'SELLER')) fail('QUOTE_INVALID', again);
  // The full address: from the server's own record for a seller's price (the token only has a hash of it), from the
  // buyer's own token otherwise.
  let dropoff: Addr;
  if (q.by === 'S') {
    if (!e.dropoff || !q.dh || dropoffHash(secret, e.dropoff) !== q.dh) fail('QUOTE_EXPIRED', 'The buyer changed the delivery address. ' + again);
    dropoff = e.dropoff!;
  } else dropoff = q.dropoff;
  const deliveryFee = fromKobo(toKobo(q.price) + toKobo(q.cover) + toKobo(q.markup));
  return {
    quote: q,
    fields: {
      amount: fromKobo(toKobo(e.itemNgn) + toKobo(deliveryFee)), deliveryFee, deliveryFeeState: 'QUOTED', deliveryBookedPrice: null, deliveryMethod: 'COURIER',
      deliveryChoice: 'COURIER',
      // The buyer's address is kept where only the buyer (and the server) can read it; the quote itself, which both
      // sides read, carries the area only.
      deliveryDropoff: sealAddress(secret, dropoff), deliveryDropoffArea: dropoffArea(dropoff),
      deliveryQuote: JSON.stringify({ provider: q.provider, service: q.service, price: q.price, cover: q.cover, markup: q.markup, eta: q.eta ?? null,
        weightKg: q.weightKg, dims: q.dims ?? null, dropoffArea: dropoffArea(dropoff), sellerId: q.s, chosenBy: q.by === 'S' ? 'SELLER' : 'BUYER', quotedAt: new Date().toISOString() }),
    },
  };
}
