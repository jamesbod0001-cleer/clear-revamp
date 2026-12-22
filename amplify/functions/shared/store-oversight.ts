/**
 * Sellers & stores oversight (admin console): live boosts, price drops and shop promo codes, with the few controls
 * that have a real effect in the seller's shop. Nothing here moves money: pausing a boost does not refund it and does
 * not add days back; ending a price drop or a promo code only stops the lower price for new orders.
 */
// A conditional update of one Listing (the change is refused if the row moved on). Kept here rather than importing
// payment-settlement, so the console's read function does not pull in the money modules.
async function moneyUpdate(client: any, model: 'Listing', input: any, condition: any) {
  const r = await client.graphql({ query: `mutation Oversee${model}($input: Update${model}Input!, $condition: Model${model}ConditionInput) { update${model}(input: $input, condition: $condition) { id } }`, variables: { input, condition } });
  if (r.errors?.length || !r.data?.[`update${model}`]) throw new Error(`${model} changed`);
}

const DAY = 86_400_000;
/** A promo code used this many times a day on average, and at least this many times, is listed to check for abuse. */
export const PROMO_BUSY_PER_DAY = 10;
/** The app refuses a price drop within 30 days of raising the price (storefront-action); one that slipped through is flagged. */
export const RAISED_BEFORE_DROP_DAYS = 30;

type Row = Record<string, any>;
const iso = (ms: number) => new Date(ms).toISOString();

export function boostRows(boosts: Row[], listings: Map<string, Row>, stores: Map<string, Row>, now = Date.now()) {
  const at = iso(now);
  return boosts.filter(b => b.endsAt > at)
    .map(b => {
      const l = listings.get(b.listingId);
      const paused = !!b.pausedAt;
      return { id: b.id, listingId: b.listingId, listingTitle: l?.title ?? '', storeName: stores.get(b.storefrontId)?.name ?? '', ownerId: b.ownerId,
        amount: b.amount, startsAt: b.startsAt, endsAt: b.endsAt, state: paused ? 'PAUSED' : l?.boostedUntil && l.boostedUntil > at ? 'LIVE' : 'ENDED',
        pausedAt: b.pausedAt ?? null };
    })
    .sort((a, b) => String(a.endsAt).localeCompare(String(b.endsAt)));
}

export function dropRows(listings: Row[], stores: Map<string, Row>, now = Date.now()) {
  const at = iso(now);
  return listings.filter(l => l.priceDropAmount != null && l.priceDropEndsAt && l.priceDropEndsAt > at)
    .map(l => {
      const raised = l.lastPriceIncreaseAt && l.lastPriceDropAt && Date.parse(l.lastPriceDropAt) - Date.parse(l.lastPriceIncreaseAt) < RAISED_BEFORE_DROP_DAYS * DAY
        && Date.parse(l.lastPriceIncreaseAt) <= Date.parse(l.lastPriceDropAt);
      return { listingId: l.id, title: l.title, storeName: stores.get(l.storefrontId)?.name ?? '', ownerId: l.ownerId, price: l.price, dropPrice: l.priceDropAmount,
        percent: l.price ? Math.round((1 - l.priceDropAmount / l.price) * 100) : null, endsAt: l.priceDropEndsAt,
        flag: raised ? 'The regular price was raised less than 30 days before this drop, so the discount may not be real.' : null };
    })
    .sort((a, b) => Number(!!b.flag) - Number(!!a.flag) || String(a.endsAt).localeCompare(String(b.endsAt)));
}

export function promoRows(promos: Row[], stores: Map<string, Row>, now = Date.now()) {
  const at = iso(now);
  return promos.map(p => {
    const live = !p.endsAt || p.endsAt > at;
    const days = Math.max(1, (now - (Date.parse(p.createdAt ?? '') || now)) / DAY);
    const perDay = Math.round(((p.uses ?? 0) / days) * 10) / 10;
    const busy = live && (p.uses ?? 0) >= PROMO_BUSY_PER_DAY && perDay >= PROMO_BUSY_PER_DAY;
    return { storefrontId: p.storefrontId, storeName: stores.get(p.storefrontId)?.name ?? '', ownerId: p.ownerId, code: p.code, percent: p.percent, uses: p.uses ?? 0,
      usesPerDay: perDay, endsAt: p.endsAt ?? null, live,
      flag: busy ? `Used about ${perDay} times a day. Check it has not been shared on a coupon site.` : null };
  }).sort((a, b) => Number(!!b.flag) - Number(!!a.flag) || Number(b.live) - Number(a.live) || b.uses - a.uses);
}

/** Cleer pauses a live boost: the listing stops showing as Sponsored. No refund, and the days do not come back. */
export async function pauseBoost(client: any, boostId: string, actorId: string, now = Date.now()) {
  const { data: b } = await client.models.ListingBoost.get({ id: boostId });
  if (!b) throw new Error('NOT_FOUND|Boost not found.');
  if (b.pausedAt) throw new Error('ALREADY_PAUSED|This boost is already paused.');
  if (b.endsAt <= iso(now)) throw new Error('ENDED|This boost has already ended.');
  const { data: l } = await client.models.Listing.get({ id: b.listingId });
  if (!l) throw new Error('NOT_FOUND|The product is gone.');
  await client.models.ListingBoost.update({ id: b.id, pausedAt: iso(now), pausedById: actorId });
  if (l.boostedUntil) {
    try { await moneyUpdate(client, 'Listing', { id: l.id, boostedUntil: null }, { boostedUntil: { eq: l.boostedUntil } }); }
    catch { await client.models.ListingBoost.update({ id: b.id, pausedAt: null, pausedById: null }); throw new Error('CHANGED|The product just changed. Reload and try again.'); }
  }
  return { boost: b, listing: l };
}

/** Puts a paused boost back until its original end. Time paused is not added back. */
export async function resumeBoost(client: any, boostId: string, now = Date.now()) {
  const { data: b } = await client.models.ListingBoost.get({ id: boostId });
  if (!b) throw new Error('NOT_FOUND|Boost not found.');
  if (!b.pausedAt) throw new Error('NOT_PAUSED|This boost is not paused.');
  if (b.endsAt <= iso(now)) throw new Error('ENDED|This boost has already ended.');
  const { data: l } = await client.models.Listing.get({ id: b.listingId });
  if (!l || l.active === false) throw new Error('UNAVAILABLE|The product is not on sale any more.');
  // The seller bought a new boost while this one was paused: theirs stands, this one stays paused.
  if (l.boostedUntil && l.boostedUntil > iso(now)) throw new Error('ALREADY_BOOSTED|The seller has boosted this product again since. Their new boost stands.');
  if (l.boostedUntil) {
    try { await moneyUpdate(client, 'Listing', { id: l.id, boostedUntil: b.endsAt }, { boostedUntil: { eq: l.boostedUntil } }); }
    catch { throw new Error('CHANGED|The product just changed. Reload and try again.'); }
  } else {
    const saved = await client.models.Listing.update({ id: l.id, boostedUntil: b.endsAt });
    if (saved.errors?.length) throw new Error('SAVE_FAILED|The boost could not be resumed. Try again.');
  }
  await client.models.ListingBoost.update({ id: b.id, pausedAt: null, pausedById: null });
  return { boost: b, listing: l };
}

/** Ends a live price drop: the regular price applies again to new orders. Orders already placed keep their price. */
export async function endPriceDrop(client: any, listingId: string, now = Date.now()) {
  const { data: l } = await client.models.Listing.get({ id: listingId });
  if (!l) throw new Error('NOT_FOUND|Product not found.');
  if (l.priceDropAmount == null || !l.priceDropEndsAt || l.priceDropEndsAt <= iso(now)) throw new Error('NOT_LIVE|This product has no live price drop.');
  try { await moneyUpdate(client, 'Listing', { id: l.id, priceDropAmount: null, priceDropEndsAt: null }, { priceDropEndsAt: { eq: l.priceDropEndsAt } }); }
  catch { throw new Error('CHANGED|The product just changed. Reload and try again.'); }
  return l;
}

/** Ends a shop's promo code now, using its own end time, so checkout stops accepting it. */
export async function endPromo(client: any, storefrontId: string, now = Date.now()) {
  const { data: p } = await client.models.StorePromo.get({ storefrontId });
  if (!p) throw new Error('NOT_FOUND|This shop has no promo code.');
  if (p.endsAt && p.endsAt <= iso(now)) throw new Error('NOT_LIVE|This code has already ended.');
  const saved = await client.models.StorePromo.update({ storefrontId, endsAt: iso(now) });
  if (saved.errors?.length) throw new Error('SAVE_FAILED|The code could not be ended. Try again.');
  return p;
}
