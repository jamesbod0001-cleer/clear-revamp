import { bundlePartsOf } from './storefront-stock';
import { assertListingMedia } from './upload-ownership';

const fail = (code: string, msg?: string): never => { const e = new Error(msg ? `${code}|${msg}` : code); e.name = code; throw e; };

export const BUNDLE_LIMITS = { minItems: 2, maxItems: 5, maxEach: 10 } as const;

/** Items that can go in a bundle: the seller's own, on sale, physical, not a bundle, booking or pre-order. */
const bundleable = (l: any, sub: string) => l && l.ownerId === sub && l.active !== false && l.category === 'physical_goods'
  && !bundlePartsOf(l) && !l.bookingStartsAt && !l.preOrderDeliveryDate;

/**
 * Create or edit a bundle. The price must be below the items' total, so "Save ₦X" is always true.
 * A bundle has no stock of its own: it is available while every item has enough.
 */
export async function upsertBundle(client: any, sub: string, store: any, p: any, now: string, uploader = sub) {
  if (!store) fail('NOT_FOUND');
  const title = String(p.title ?? '').trim().slice(0, 120);
  const price = Number(p.price);
  if (!title || !Number.isFinite(price) || price < 100) fail('INVALID_LISTING', 'Add a title and a price of at least ₦100.');
  const raw = Array.isArray(p.items) ? p.items : [];
  const items = raw.map((i: any) => ({ listingId: String(i?.listingId ?? ''), quantity: Number(i?.quantity ?? 1) }));
  if (items.length < BUNDLE_LIMITS.minItems || items.length > BUNDLE_LIMITS.maxItems) fail('INVALID_BUNDLE', 'Choose 2 to 5 items for the bundle.');
  if (new Set(items.map((i: any) => i.listingId)).size !== items.length) fail('INVALID_BUNDLE', 'Each item can be added once. Change its quantity instead.');
  if (items.some((i: any) => !Number.isInteger(i.quantity) || i.quantity < 1 || i.quantity > BUNDLE_LIMITS.maxEach)) fail('INVALID_BUNDLE', 'Choose 1 to 10 of each item.');
  let total = 0;
  const methods: string[][] = [];
  // 2 to 5 items: read together, then checked in order as before.
  const parts = await Promise.all(items.map((i: any) => client.models.Listing.get({ id: i.listingId }).then((r: any) => r.data)));
  for (const [n, i] of items.entries()) {
    const l = parts[n];
    if (!bundleable(l, sub) || l.id === p.id) fail('INVALID_BUNDLE', 'Bundles can only include your own products that are on sale now.');
    total += l.price * i.quantity;
    methods.push(l.deliveryMethods ?? ['COURIER', 'MEETUP']);
  }
  await assertListingMedia(client, uploader, Array.isArray(p.photos) ? p.photos.map((x: any) => x?.key) : p.photos);
  if (price >= total) fail('BUNDLE_PRICE', `Set the bundle price below ₦${Math.round(total).toLocaleString('en-NG')}, the items’ total.`);
  // Only delivery methods every item offers.
  const deliveryMethods = methods.reduce((a, b) => a.filter(m => b.includes(m)));
  const fields = { title, description: p.description ? String(p.description).slice(0, 600) : null, price, category: 'physical_goods',
    photos: p.photos, bundleItems: items, stock: null, deliveryMethods: deliveryMethods.length ? deliveryMethods : ['MEETUP'],
    collection: 'Bundles', tag: null };
  if (p.id) {
    const { data: existing } = await client.models.Listing.get({ id: p.id });
    if (!existing || existing.ownerId !== sub || !bundlePartsOf(existing)) fail('NOT_FOUND');
    const { data } = await client.models.Listing.update({ id: existing.id, ...fields });
    return { id: data?.id ?? existing.id };
  }
  const { data, errors } = await client.models.Listing.create({ storefrontId: store.id, ownerId: sub, ...fields, active: true, soldCount: 0, createdAt: now });
  if (errors?.length || !data) fail('SAVE_FAILED', 'We could not save this bundle. Please try again.');
  return { id: data.id };
}

/** At checkout: every item must still be on sale with enough stock for this many bundles. */
export async function assertBundleAvailable(client: any, listing: any, quantity: number) {
  const parts = bundlePartsOf(listing);
  if (!parts) return;
  // Read together at checkout, then checked in order as before.
  const listings = await Promise.all(parts.map((part: any) => client.models.Listing.get({ id: part.listingId }).then((r: any) => r.data)));
  for (const [n, part] of parts.entries()) {
    const l = listings[n];
    if (!l || l.active === false || l.ownerId !== listing.ownerId) fail('UNAVAILABLE', 'An item in this bundle is no longer for sale.');
    if (l.stock != null && l.stock < part.quantity * quantity) fail('OUT_OF_STOCK', 'An item in this bundle is sold out or there are not enough left.');
  }
}
