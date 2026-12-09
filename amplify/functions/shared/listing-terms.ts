import { RULES } from './rules';
import { fail } from './auth.utils';

/**
 * What a listing says about delivery and, for a service, its call-out fee and how it is priced (Nearby,
 * Nearby-Service). Validated here and applied at checkout (storefront-action buyListing):
 *  - ownDeliveryFee / ownDeliveryDays: the shop's own rider. The fee is added to what the buyer pays and held with
 *    the item; it is the seller's only once the item reaches the buyer (deliveryFeeState SELLER_SHIPS, the same rule
 *    as a seller's own rider chosen on a deal). Goods sent by rider only.
 *  - callOutFee: added to the job's price and held with it, like the price.
 *  - partsIncluded: whether the price includes parts. Said on the result; changes no money.
 *  - priceKind QUOTE: the price is an estimate ("From ₦15,300"). Such a listing is never bought at that price: the
 *    buyer asks for a quote.
 * A key the form does not send is left as it was.
 */
export type ListingTerms = { ownDeliveryFee?: number | null; ownDeliveryDays?: number | null; callOutFee?: number | null; partsIncluded?: boolean | null; priceKind?: string | null };

const kobo2 = (n: number) => Math.round(n * 100) / 100;

export function listingTerms(p: any, category: string, deliveryMethods: string[], before: ListingTerms = {}): ListingTerms {
  const out: ListingTerms = {};
  const service = category === 'service_work';
  const has = (k: string) => Object.hasOwn(p ?? {}, k);
  if (has('ownDeliveryFee') || has('ownDeliveryDays')) {
    const fee = has('ownDeliveryFee') ? p.ownDeliveryFee : before.ownDeliveryFee;
    const days = has('ownDeliveryDays') ? p.ownDeliveryDays : before.ownDeliveryDays;
    if (fee == null) { out.ownDeliveryFee = null; out.ownDeliveryDays = null; }
    else {
      if (service || !deliveryMethods.includes('RIDER')) fail('INVALID_DELIVERY_FEE', 'A delivery fee is only for goods you send with your own rider.');
      if (typeof fee !== 'number' || !(fee >= 0 && fee <= RULES.orders.listingOwnDeliveryFeeMax)) fail('INVALID_DELIVERY_FEE', `Enter your rider’s fee, from ₦0 to ₦${RULES.orders.listingOwnDeliveryFeeMax.toLocaleString('en-NG')}.`);
      if (!Number.isInteger(days) || days < 0 || days > RULES.orders.listingOwnDeliveryDaysMax) fail('INVALID_DELIVERY_DAYS', 'Choose when your rider delivers: today, tomorrow or within a week.');
      out.ownDeliveryFee = kobo2(fee); out.ownDeliveryDays = days;
    }
  }
  if (has('callOutFee')) {
    if (p.callOutFee == null) out.callOutFee = null;
    else if (!service) fail('INVALID_CALL_OUT', 'A call-out fee is only for a service.');
    else if (typeof p.callOutFee !== 'number' || !(p.callOutFee >= 0 && p.callOutFee <= RULES.orders.listingCallOutFeeMax)) fail('INVALID_CALL_OUT', `Enter a call-out fee from ₦0 to ₦${RULES.orders.listingCallOutFeeMax.toLocaleString('en-NG')}.`);
    else out.callOutFee = kobo2(p.callOutFee);
  }
  if (has('partsIncluded')) {
    if (p.partsIncluded != null && (!service || typeof p.partsIncluded !== 'boolean')) fail('INVALID_LISTING', 'Say whether parts are included only for a service.');
    out.partsIncluded = p.partsIncluded ?? null;
  }
  if (has('priceKind')) {
    if (p.priceKind != null && (!service || !['FIXED', 'QUOTE'].includes(p.priceKind))) fail('INVALID_LISTING', 'A service is priced fixed, or after a look.');
    out.priceKind = p.priceKind ?? null;
  }
  return out;
}

/** What buying this listing adds on top of the item price, and how the shop's rider delivers it. */
export function checkoutExtras(l: any, p: any): { callOut: number; ownRider: { fee: number; days: number } | null } {
  if (l.priceKind === 'QUOTE') fail('QUOTE_ONLY', 'This provider prices the job after a look. Ask for a quote instead.');
  const callOut = l.category === 'service_work' && Number(l.callOutFee) > 0 ? kobo2(Number(l.callOutFee)) : 0;
  // The buyer saw these amounts: a change since then stops checkout, as a price change does.
  if (Object.hasOwn(p ?? {}, 'expectedCallOutFee') && (p.expectedCallOutFee ?? 0) !== callOut) {
    fail('LISTING_CHANGED', 'The call-out fee changed. Refresh the shop to check it.');
  }
  if (p?.ownRider !== true) return { callOut, ownRider: null };
  if (p.quoteToken != null) fail('INVALID_DELIVERY', 'Choose the shop’s rider or a courier, not both.');
  const methods: string[] = Array.isArray(l.deliveryMethods) ? l.deliveryMethods : [];
  if (l.category !== 'physical_goods' || !methods.includes('RIDER') || !Number.isFinite(l.ownDeliveryFee)) fail('INVALID_DELIVERY', 'This shop doesn’t deliver this item with its own rider.');
  const fee = kobo2(Number(l.ownDeliveryFee));
  if (Object.hasOwn(p, 'expectedOwnDeliveryFee') && p.expectedOwnDeliveryFee !== fee) fail('LISTING_CHANGED', 'The delivery fee changed. Refresh the shop to check it.');
  return { callOut, ownRider: { fee, days: Number(l.ownDeliveryDays ?? 0) } };
}

/**
 * The deal fields for the shop's own rider: the fee is held with the item and is the seller's only once it is
 * delivered, as for a seller's own rider chosen on a deal (delivery-action sellerChooseDelivery).
 */
export function ownRiderFields(itemNgn: number, rider: { fee: number; days: number }, sellerId: string, now: string) {
  const amount = kobo2(itemNgn + rider.fee);
  return {
    amount, deliveryChoice: 'SELF', deliveryParcelConfirmed: true,
    ...(rider.fee > 0 ? {
      deliveryFee: rider.fee, deliveryFeeState: 'SELLER_SHIPS',
      deliveryQuote: JSON.stringify({ provider: 'own_rider', service: 'Seller’s own rider', price: rider.fee, cover: 0, markup: 0, etaDays: rider.days, sellerId, chosenBy: 'BUYER', quotedAt: now }),
    } : {}),
  };
}
