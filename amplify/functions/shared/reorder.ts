import { fail } from './auth.utils';
import { DELIVERY_METHODS } from './nearby-storefronts';
import { publicSeller } from './public-seller';
import { RULES, itemAmountOf } from './rules';

/**
 * Back-2-Reorder: for a buyer's finished shop order, the same listing as it is today, so they can order it again.
 * Only the buyer of a released deal that came from a shop listing gets it. The price is today's (the sale price while
 * a sale runs); `lastPrice` is what they paid for the item, without delivery. `available` is false when the shop or
 * listing is closed, out of stock, or the seller can't take orders; the buyer is then pointed to other sellers.
 */
export async function reorderInfo(client: any, sub: string, p: any, now = Date.now()) {
  const id = typeof p?.agreementId === 'string' && /^[a-zA-Z0-9-]{1,64}$/.test(p.agreementId) ? p.agreementId : fail('NOT_FOUND', 'Deal not found.');
  const deal = (await client.models.Agreement.get({ id })).data;
  if (!deal || deal.senderId !== sub) fail('NOT_FOUND', 'Deal not found.');
  const none = { reorderable: false };
  if (deal.status !== 'RELEASED' || typeof deal.storefrontListingId !== 'string') return none;
  const listing = (await client.models.Listing.get({ id: deal.storefrontListingId })).data;
  if (!listing) return none;
  const shop = (await client.models.Storefront.get({ id: listing.storefrontId })).data;
  if (!shop) return none;
  const owner = (await client.models.User.get({ id: shop.ownerId })).data;
  const seller = publicSeller(owner);
  const price = Number.isFinite(listing.price) && listing.price > 0 ? listing.price : null;
  const saleActive = price != null && Date.parse(listing.priceDropEndsAt ?? '') > now &&
    Number.isFinite(listing.priceDropAmount) && listing.priceDropAmount >= 100 && listing.priceDropAmount < price;
  const inStock = listing.category === 'service_work' || !Number.isInteger(listing.stock) || listing.stock > 0;
  return {
    reorderable: true,
    listingId: listing.id, handle: shop.handle, storeName: shop.name, title: listing.title,
    trust: seller?.active ? seller.trust : null,
    lastPrice: itemAmountOf(deal), lastAt: deal.releasedAt ?? deal.fundedAt ?? deal.createdAt ?? null,
    price: saleActive ? listing.priceDropAmount : price,
    available: price != null && listing.active !== false && inStock && shop.status === 'LIVE' && !!seller?.active,
    category: listing.category === 'service_work' ? 'service_work' : 'physical_goods',
    delivery: Array.isArray(listing.deliveryMethods) ? DELIVERY_METHODS.filter(m => listing.deliveryMethods.includes(m)) : [],
    pickup: shop.offerPickup === true, courierReady: shop.courierReady === true,
    // The same terms Find shows (shared/listing-terms.ts), so the total here is the one checkout charges.
    ownDeliveryFee: listing.category !== 'service_work' && Array.isArray(listing.deliveryMethods) && listing.deliveryMethods.includes('RIDER') && Number.isFinite(listing.ownDeliveryFee) ? listing.ownDeliveryFee : null,
    ownDeliveryDays: Number.isInteger(listing.ownDeliveryDays) ? listing.ownDeliveryDays : null,
    callOutFee: listing.category === 'service_work' && Number.isFinite(listing.callOutFee) ? listing.callOutFee : null,
    partsIncluded: listing.category === 'service_work' && typeof listing.partsIncluded === 'boolean' ? listing.partsIncluded : null,
    priceKind: listing.category === 'service_work' && listing.priceKind === 'QUOTE' ? 'QUOTE' : null,
  };
}

/**
 * Back-1-Home "Buy again": of the finished deals the app names (newest first), the shop orders that can be ordered
 * again today, one per listing, in the same order. A deal that isn't the caller's, isn't a released shop order, or
 * whose listing can't be ordered right now is left out, so Home only offers what a tap can really buy.
 */
export async function buyAgain(client: any, sub: string, p: any, now = Date.now()) {
  const { buyAgainCandidates, buyAgainShown } = RULES.comeBack;
  const ids = [...new Set((Array.isArray(p?.agreementIds) ? p.agreementIds : []).filter((x: unknown) => typeof x === 'string'))].slice(0, buyAgainCandidates) as string[];
  const items: any[] = [];
  const listings = new Set<string>();
  for (const agreementId of ids) {
    if (items.length >= buyAgainShown) break;
    let r: any;
    try { r = await reorderInfo(client, sub, { agreementId }, now); }
    catch (e: any) { if (e?.name === 'NOT_FOUND') continue; throw e; }
    if (!r.reorderable || !r.available || listings.has(r.listingId)) continue;
    listings.add(r.listingId);
    items.push({ agreementId, ...r });
  }
  return { items };
}
