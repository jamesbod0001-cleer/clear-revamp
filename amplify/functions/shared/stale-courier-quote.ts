/**
 * A buyer's courier price is worked out from one seller's saved pickup (their street address and phone). When a
 * different seller accepts the deal, that price and address no longer apply: the address is someone else's, and a
 * courier would be booked to collect from it. Returns the fields that remove them, or null when the price stands.
 */
export function staleCourierPatch(item: any, sellerId: string): Record<string, unknown> | null {
  if (item?.initiatorRole !== 'SENDER' || item.deliveryFeeState !== 'QUOTED') return null;
  let quote: any = null;
  try { quote = typeof item.deliveryQuote === 'string' ? JSON.parse(item.deliveryQuote) : item.deliveryQuote; } catch { quote = null; }
  if (!quote?.sellerId || quote.sellerId === sellerId) return null;
  const itemNgn = Math.round((Number(item.amount) - (Number(item.deliveryFee) || 0)) * 100) / 100;
  return { amount: itemNgn, deliveryFee: null, deliveryQuote: null, deliveryFeeState: null, deliveryPickup: null, deliveryParcel: null, deliveryParcelConfirmed: null, deliveryChoice: null };
}

export const STALE_COURIER_NOTICE = {
  title: 'Choose delivery again',
  body: 'Someone else accepted this deal, so the courier price you saw no longer applies. Open the deal to see courier prices before you pay.',
};
