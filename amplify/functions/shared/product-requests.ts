import { randomUUID } from 'node:crypto';
import { mapLimit } from './map-limit';
import { fail } from './auth.utils';
import { listAll } from './list-all';
import { assertNotBlocked } from './blocks';
import { createActivityRecord } from './activity.utils';
import { cityVariants, clean as cleanPlace, distanceKm } from './nearby-storefronts';
import { publicSeller, sellerMayAcceptOrders } from './public-seller';
import { preAccepted, sellerPayoutDestination } from './seller-checkout';
import { RULES } from './rules';
import { askItem, type ShopAskStore } from './shop-ask';

/**
 * "Your requests" on Find a product: which shops (found on Google) a buyer asked about an item, from the buyer's
 * own WhatsApp or phone, or had Cleer ask for them (shared/shop-ask.ts). When the buyer asks, Cleer cannot see the
 * reply, so the buyer records it with a tap; when Cleer asks, the shop's reply is recorded here. The deadline job
 * nudges the buyer when a shop is slow.
 */

export type ShopState = 'ASKED' | 'HAS_IT' | 'NO' | 'NO_REPLY';
export type RequestShop = {
  key: string; name: string; phone: string | null; mapUrl: string | null;
  askedAt: string; state: ShopState; remindedAt?: string | null;
  agreementId?: string | null; dealAt?: string | null; dealNudgedAt?: string | null;
  // Cleer asked this shop on WhatsApp for the buyer: when, what it answered, and whether the message could not go.
  cleerAskedAt?: string | null; reply?: string | null; repliedAt?: string | null; cleerFailed?: boolean;
};

export const REQUEST_RULES = {
  openDays: 7,            // a request closes by itself after a week
  keepClosedDays: 30,     // closed requests are deleted after this
  noReplyNudgeMs: 2 * 3_600_000,
  dealNudgeMs: 24 * 3_600_000,
  maxShops: 10,
  maxOpen: 10,
};
const STATES: ShopState[] = ['ASKED', 'HAS_IT', 'NO', 'NO_REPLY'];
const DAY = 86_400_000;

const clean = (v: unknown, max: number) => typeof v === 'string' ? v.normalize('NFKC').replace(/\s+/g, ' ').trim().slice(0, max) : '';
const itemKey = (item: string) => item.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
const nigerianPhone = (v: unknown) => typeof v === 'string' && /^\+234\d{10}$/.test(v) ? v : null;
const googleMap = (v: unknown) => {
  if (typeof v !== 'string') return null;
  try {
    const u = new URL(v);
    return u.protocol === 'https:' && u.host === 'www.google.com' && ['/maps/dir/', '/maps/search/'].includes(u.pathname) ? u.toString() : null;
  } catch { return null; }
};
export const shopKey = (name: string, phone: string | null) => phone ?? `name:${itemKey(name)}`;
const shopsOf = (row: any): RequestShop[] => {
  const raw = typeof row?.shops === 'string' ? JSON.parse(row.shops) : row?.shops;
  return Array.isArray(raw) ? raw : [];
};

/** What the app is given: never another person's data, only the owner's own request. */
export function requestView(row: any) {
  return {
    id: row.id, item: row.item, area: row.area ?? null, status: row.status, openedAt: row.openedAt,
    closedReason: row.closedReason ?? null,
    shops: shopsOf(row).map(s => ({ key: s.key, name: s.name, phone: s.phone, mapUrl: s.mapUrl, askedAt: s.askedAt,
      state: s.state, remindedAt: s.remindedAt ?? null, agreementId: s.agreementId ?? null,
      cleerAskedAt: s.cleerAskedAt ?? null, reply: s.reply ?? null, repliedAt: s.repliedAt ?? null, cleerFailed: s.cleerFailed === true })),
    // "Wanted": posted to Cleer sellers near the buyer, and the offers they sent back.
    wanted: row.wanted === true, budget: row.budget ?? null, postedAt: row.postedAt ?? null, sellersTold: row.sellersTold ?? 0,
    // Find-Ask / Find-Quotes: a product or a service job, and the structured details the buyer gave.
    kind: row.kind === 'SERVICE' ? 'SERVICE' : 'PRODUCT', spec: specOf(row.spec),
    offers: offersOf(row).map(o => ({ id: o.id, storeName: o.storeName, handle: o.handle, price: o.price, note: o.note ?? null,
      at: o.at, state: o.state, agreementId: o.agreementId ?? null, sellerVerified: o.sellerVerified === true, sellerCompleted: o.sellerCompleted ?? 0,
      sellerTrust: Number.isFinite(o.sellerTrust) ? o.sellerTrust : null, shopCity: o.shopCity ?? null,
      pickup: o.pickup === true, courier: o.courier === true, when: o.when ?? null })),
  };
}

/**
 * Text other people will read (a Wanted item, an offer note, a price note): no phone numbers however they are spaced,
 * no emails, links or @handles, so nobody is pulled off Cleer before the money is protected.
 */
export function cleanUserText(v: unknown, max: number): string {
  if (typeof v !== 'string') return '';
  return v.normalize('NFKC')
    .replace(/[\w.+-]+@[\w-]+\.[\w.]+/g, '')
    .replace(/https?:\/\/\S+|www\.\S+|\b[\w.-]+\.(?:com|ng|net|org|io|co|me|app|link|ly)(?:\/\S*)?/gi, '')
    .replace(/@[A-Za-z0-9_.]{2,}/g, '')
    // Any run of 7 or more digits, even split by spaces, dashes or dots, is treated as a phone or account number.
    .replace(/\+?\d[\d\s().-]{6,}\d/g, m => (m.replace(/\D/g, '').length >= 7 ? '' : m))
    .replace(/\s+/g, ' ').trim().slice(0, max);
}

export type Offer = {
  id: string; sellerId: string; storeName: string; handle: string; price: number; note?: string | null; at: string;
  state: 'OPEN' | 'ACCEPTED' | 'DECLINED' | 'ENDED'; agreementId?: string | null; sellerVerified?: boolean; sellerCompleted?: number;
  /** The shop's trust score, where it is and how it hands over, when the offer was made; for a job, when they can come. */
  sellerTrust?: number | null; shopCity?: string | null; pickup?: boolean; courier?: boolean; when?: string | null;
  /** The parcel size the shop said it will pack (S, M or L), so the buyer can pick a courier and pay for it with the item. */
  parcel?: string | null;
};

/** Parcel sizes a shop can pick on an offer; the same three the app shows everywhere (weight in kg, size in cm). */
export const OFFER_PARCELS: Record<string, { weightKg: number; dims: { length: number; width: number; height: number } }> = {
  S: { weightKg: 1, dims: { length: 20, width: 15, height: 10 } },
  M: { weightKg: 3.5, dims: { length: 35, width: 25, height: 20 } },
  L: { weightKg: 8, dims: { length: 50, width: 40, height: 30 } },
};

/**
 * What the buyer filled in on Find-Edit / Find-Edit-Service beyond the item: the type for a product; for a job,
 * whether parts are included and when it is needed. Kept short and free of contact details, as other people read it.
 */
export type RequestSpec = { type?: string; includes?: 'PARTS_AND_LABOUR' | 'LABOUR_ONLY'; when?: 'SOON' | 'THIS_WEEK' | 'DATE'; date?: string;
  /** Store-Wanted "within 10 km": where the buyer was, to two decimals (about 1 km). Only a distance band is ever shown. */
  near?: { lat: number; lng: number } };
export function cleanSpec(raw: unknown): RequestSpec {
  const v: any = typeof raw === 'string' ? (() => { try { return JSON.parse(raw); } catch { return {}; } })() : raw ?? {};
  const out: RequestSpec = {};
  const type = cleanUserText(v?.type, 60);
  if (type) out.type = type;
  if (v?.includes === 'PARTS_AND_LABOUR' || v?.includes === 'LABOUR_ONLY') out.includes = v.includes;
  if (v?.when === 'SOON' || v?.when === 'THIS_WEEK') out.when = v.when;
  if (v?.when === 'DATE' && typeof v?.date === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(v.date) && !Number.isNaN(Date.parse(v.date))) { out.when = 'DATE'; out.date = v.date; }
  const near = nearPoint(v?.near);
  if (near) out.near = near;
  return out;
}
const specOf = (raw: unknown) => cleanSpec(raw);

/** The details as one line in a notice to a shop: "long grain · any brand", "parts and labour · needed today or tomorrow". */
export function specText(spec: RequestSpec) {
  return [
    spec.type,
    spec.includes === 'PARTS_AND_LABOUR' ? 'parts and labour' : spec.includes === 'LABOUR_ONLY' ? 'labour only' : null,
    spec.when === 'SOON' ? 'needed today or tomorrow' : spec.when === 'THIS_WEEK' ? 'needed this week' : spec.when === 'DATE' ? `needed on ${spec.date}` : null,
  ].filter(Boolean).join(' · ');
}
const offersOf = (row: any): Offer[] => {
  const raw = typeof row?.offers === 'string' ? JSON.parse(row.offers) : row?.offers;
  return Array.isArray(raw) ? raw : [];
};
export const WANTED_RULES = { maxSellersTold: 30, maxOffers: 20, noteMax: 160, whenMax: 40, minPrice: 100, maxPrice: 50_000_000,
  // "within 10 km": the bands a seller sees, never the exact distance; past the last band nothing is said.
  distanceBandsKm: [1, 2, 5, 10, 20, 50] };

/** A point rounded to two decimals (about 1 km), or null when it isn't a real one. */
export function nearPoint(raw: any): { lat: number; lng: number } | null {
  const lat = Number(raw?.lat ?? raw?.latitude), lng = Number(raw?.lng ?? raw?.longitude);
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180 || (lat === 0 && lng === 0)) return null;
  return { lat: Math.round(lat * 100) / 100, lng: Math.round(lng * 100) / 100 };
}

/** The smallest band the distance fits in ("within 10 km"), or null when there is no point on either side or it is farther. */
export function withinKm(shop: { lat?: number | null; lng?: number | null } | null, buyer: { lat: number; lng: number } | null | undefined): number | null {
  if (!buyer || shop?.lat == null || shop?.lng == null || !Number.isFinite(shop.lat) || !Number.isFinite(shop.lng)) return null;
  const km = distanceKm({ latitude: shop.lat, longitude: shop.lng }, { latitude: buyer.lat, longitude: buyer.lng });
  return WANTED_RULES.distanceBandsKm.find(b => km <= b) ?? null;
}
/** ₦480,000, or ₦480,000.50 when there are kobo: how people write prices in a message. */
const money = (n: number) => '₦' + Number(n).toLocaleString('en-NG', { minimumFractionDigits: Number.isInteger(Number(n)) ? 0 : 2, maximumFractionDigits: 2 });
const FUNDED_OR_LATER = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED', 'DISPUTED'];

const UPDATE_IF = /* GraphQL */ `mutation UpdateProductRequestIf($input: UpdateProductRequestInput!, $condition: ModelProductRequestConditionInput) {
  updateProductRequest(input: $input, condition: $condition) { id }
}`;

/** Saves a change only if nobody else saved one first (the buyer on another device, or the nudge job). */
async function saveIf(client: any, row: any, patch: Record<string, unknown>) {
  try {
    const r = await client.graphql({ query: UPDATE_IF, variables: {
      input: { id: row.id, ...patch, version: (row.version ?? 0) + 1 },
      condition: { version: { eq: row.version ?? 0 } },
    } });
    return !r.errors?.length && !!r.data?.updateProductRequest;
  } catch { return false; }
}

async function getRow(client: any, id: string) {
  const r = await client.models.ProductRequest.get({ id });
  if (r.errors?.length) throw new Error('ProductRequest lookup failed');
  return r.data;
}

async function ownRow(client: any, sub: string, id: unknown) {
  if (typeof id !== 'string' || !/^[a-zA-Z0-9-]{1,64}$/.test(id)) fail('NOT_FOUND', 'Request not found.');
  const row = await getRow(client, id);
  if (!row || row.ownerId !== sub) fail('NOT_FOUND', 'Request not found.');
  return row;
}

/** Re-reads and retries a few times when another write got in first. */
async function change(client: any, sub: string, id: unknown, edit: (row: any) => Record<string, unknown> | null,
  load: (id: unknown) => Promise<any> = id => ownRow(client, sub, id)) {
  for (let i = 0; i < 4; i++) {
    const row = await load(id);
    const patch = edit(row);
    if (!patch) return requestView(row);
    if (await saveIf(client, row, patch)) return requestView({ ...row, ...patch });
  }
  fail('BUSY', 'Something changed at the same time. Please try again.');
}

export async function openRequests(client: any, sub: string) {
  const rows = await listAll<any>(nextToken => client.models.ProductRequest.productRequestsByOwner({ ownerId: sub }, { sortDirection: 'DESC', limit: 50, nextToken }));
  return rows.filter(r => r.ownerId === sub && r.status === 'OPEN').map(requestView);
}

/** The buyer asked a shop (or reminded one). Adds the shop to the open request for this item, or starts one. */
export async function recordAsk(client: any, sub: string, p: any, now = new Date(), cleer = false) {
  const item = clean(p?.item, 100);
  if (item.length < 2) fail('INVALID_ITEM', 'Say what you are looking for.');
  const area = clean(p?.area, 60) || null;
  const name = clean(p?.shop?.name, 80);
  if (!name) fail('INVALID_SHOP', 'Choose a shop.');
  const phone = nigerianPhone(p?.shop?.phone);
  const key = shopKey(name, phone);
  const at = now.toISOString();
  const mine = await openRequests(client, sub);
  const same = mine.find(r => itemKey(r.item) === itemKey(item));
  if (!same) {
    if (mine.length >= REQUEST_RULES.maxOpen) fail('TOO_MANY_REQUESTS', 'You have too many open requests. Close one you no longer need.');
    const shop: RequestShop = { key, name, phone, mapUrl: googleMap(p?.shop?.mapUrl), askedAt: at, state: 'ASKED', ...(cleer ? { cleerAskedAt: at } : {}) };
    const row = { id: randomUUID(), ownerId: sub, item, area, shops: JSON.stringify([shop]), status: 'OPEN', openedAt: at, version: 0 };
    const r = await client.models.ProductRequest.create(row);
    if (r.errors?.length || !r.data) fail('REQUEST_UNAVAILABLE', 'We couldn’t save this request. Please try again.');
    return requestView(row);
  }
  return change(client, sub, same.id, row => {
    const shops = shopsOf(row);
    const found = shops.find(s => s.key === key);
    if (found) {
      // Asking again is a reminder: the time asked stays, so "no reply" still counts from the first message.
      found.remindedAt = at;
      if (found.state === 'NO_REPLY') found.state = 'ASKED';
      if (cleer) { found.cleerAskedAt = at; found.cleerFailed = false; }
    } else {
      if (shops.length >= REQUEST_RULES.maxShops) fail('TOO_MANY_SHOPS', 'You have asked enough shops for this item.');
      shops.push({ key, name, phone, mapUrl: googleMap(p?.shop?.mapUrl), askedAt: at, state: 'ASKED', ...(cleer ? { cleerAskedAt: at } : {}) });
    }
    return { shops: JSON.stringify(shops), ...(area && !row.area ? { area } : {}) };
  });
}

/** The buyer says what a shop answered, or links the deal they set up with it. */
export async function updateShop(client: any, sub: string, p: any, now = new Date()) {
  const state = p?.state as ShopState | undefined;
  if (state !== undefined && !STATES.includes(state)) fail('INVALID_STATE');
  const agreementId = p?.agreementId;
  if (agreementId !== undefined) {
    if (typeof agreementId !== 'string' || !/^[a-zA-Z0-9-]{1,64}$/.test(agreementId)) fail('NOT_FOUND', 'Agreement not found.');
    const { data: a } = await client.models.Agreement.get({ id: agreementId });
    // Only a deal this buyer made, paying this shop's number.
    if (!a || a.initiatorId !== sub || a.senderId !== sub) fail('NOT_FOUND', 'Agreement not found.');
  }
  return change(client, sub, p?.id, row => {
    if (row.status !== 'OPEN') fail('CLOSED', 'This request is closed.');
    const shops = shopsOf(row);
    const shop = shops.find(s => s.key === p?.shopKey);
    if (!shop) fail('NOT_FOUND', 'Shop not found.');
    if (state) shop.state = state;
    if (agreementId) { shop.agreementId = agreementId; shop.dealAt = now.toISOString(); shop.state = 'HAS_IT'; shop.dealNudgedAt = null; }
    return { shops: JSON.stringify(shops) };
  });
}

export async function closeRequest(client: any, sub: string, p: any, now = new Date()) {
  const reason = p?.reason === 'FOUND' ? 'FOUND' : 'STOPPED';
  return change(client, sub, p?.id, row => row.status === 'OPEN' ? { status: 'CLOSED', closedReason: reason, closedAt: now.toISOString() } : null);
}

/** growthAction entry points. */
export async function productRequestAction(client: any, sub: string, action: string, p: any) {
  switch (action) {
    case 'productRequests': return { requests: await openRequests(client, sub) };
    case 'productRequestAsk': return recordAsk(client, sub, p);
    case 'productRequestShop': return updateShop(client, sub, p);
    case 'productRequestClose': return closeRequest(client, sub, p);
    case 'wantedPost': return postWanted(client, sub, p);
    case 'wantedNearMe': return wantedNearMe(client, sub);
    case 'wantedOffer': return makeOffer(client, sub, p);
    case 'wantedAcceptOffer': return acceptOffer(client, sub, p);
    case 'wantedDeclineOffer': return declineOffer(client, sub, p);
  }
  fail('UNKNOWN_ACTION');
}

/**
 * Deadline job (every 5 minutes): one "no reply yet" nudge per request after 2 hours, one "not accepted yet" nudge
 * per deal after 24 hours, closes a request once its deal is accepted or after a week, and deletes old closed ones.
 */
export async function runRequestNudges(client: any, now = new Date()) {
  const t = now.getTime();
  const rows = await listAll<any>(nextToken => client.models.ProductRequest.productRequestsByStatus({ status: 'OPEN' }, { limit: 500, nextToken }));
  const failures: unknown[] = [];
  for (const row of rows) {
    try { await nudgeOne(client, row, t); } catch (e) { failures.push(e); }
  }
  const old = new Date(t - REQUEST_RULES.keepClosedDays * DAY).toISOString();
  const closed = await listAll<any>(nextToken => client.models.ProductRequest.productRequestsByStatus({ status: 'CLOSED', openedAt: { lt: old } }, { limit: 500, nextToken }));
  for (const row of closed.filter(r => r.status === 'CLOSED' && r.openedAt < old)) {
    try { await client.models.ProductRequest.delete({ id: row.id }); } catch (e) { failures.push(e); }
  }
  if (failures.length) throw new AggregateError(failures, 'Product request nudges had failures');
}

async function nudgeOne(client: any, row: any, t: number) {
  if (Date.parse(row.openedAt) <= t - REQUEST_RULES.openDays * DAY) {
    await saveIf(client, row, { status: 'CLOSED', closedReason: 'EXPIRED', closedAt: new Date(t).toISOString() });
    return;
  }
  const shops = shopsOf(row);
  const notices: Array<() => Promise<unknown>> = [];
  let changed = false;
  let accepted = false;

  for (const s of shops) {
    if (!s.agreementId) continue;
    const { data: a } = await client.models.Agreement.get({ id: s.agreementId });
    if (!a) continue;
    if (a.status === 'AWAITING_RECIPIENT') {
      if (!s.dealNudgedAt && s.dealAt && Date.parse(s.dealAt) <= t - REQUEST_RULES.dealNudgeMs) {
        s.dealNudgedAt = new Date(t).toISOString(); changed = true;
        notices.push(() => createActivityRecord(client, row.ownerId, 'AGREEMENT', `${s.name} hasn’t accepted yet`,
          `Your payment for ${row.item} is waiting for ${s.name}. Remind them, call them, or cancel it and ask another shop. Nothing has been paid yet.`, a.id));
      }
    } else if (['CANCELLED', 'REJECTED'].includes(a.status)) {
      // Declined or cancelled before payment: the buyer can ask another shop.
      s.agreementId = null; s.state = 'NO'; changed = true;
    } else if (a.status !== 'DRAFT') {
      accepted = true;
    }
  }
  // A Cleer seller's offer the buyer took: found once it is paid; a deal that lapsed unpaid ends the offer.
  const offers = offersOf(row);
  for (const o of offers) {
    if (o.state !== 'ACCEPTED' || !o.agreementId) continue;
    const { data: a } = await client.models.Agreement.get({ id: o.agreementId });
    if (!a) continue;
    if (FUNDED_OR_LATER.includes(a.status)) accepted = true;
    else if (['CANCELLED', 'REJECTED'].includes(a.status)) { o.state = 'ENDED'; changed = true; }
  }
  if (accepted) {
    await saveIf(client, row, { status: 'CLOSED', closedReason: 'FOUND', closedAt: new Date(t).toISOString(), shops: JSON.stringify(shops), offers: JSON.stringify(offers) });
    return;
  }

  const waiting = shops.filter(s => s.state === 'ASKED' || s.state === 'NO_REPLY');
  const hasIt = shops.some(s => s.state === 'HAS_IT') || offers.some(o => o.state === 'OPEN' || o.state === 'ACCEPTED');
  const due = waiting.some(s => Date.parse(s.askedAt) <= t - REQUEST_RULES.noReplyNudgeMs);
  let nudged = false;
  if (!row.nudgedAt && !hasIt && due) {
    nudged = true;
    notices.push(() => createActivityRecord(client, row.ownerId, 'AGREEMENT', `No reply yet about ${row.item}`,
      'Shops can be slow to answer. Open Find a product to remind them, call, or ask another shop. A Cleer seller who has it can sell to you straight away.', 'find:requests'));
  }
  if (!changed && !nudged) return;
  // The notice goes out only if this run saved the change, so two runs can never send it twice.
  if (await saveIf(client, row, { shops: JSON.stringify(shops), offers: JSON.stringify(offers), ...(nudged ? { nudgedAt: new Date(t).toISOString() } : {}) })) {
    for (const n of notices) await n();
  }
}

// ---------------------------------------------------------------------------------------------------------------
// "Wanted": the buyer posts what they are looking for to verified Cleer shops in their area. A shop answers with a
// price; the buyer takes an offer and a deal is made between them, already accepted by the shop, for the buyer to pay.
// No phone number is shared either way: everything stays in Cleer until the money is protected.
// ---------------------------------------------------------------------------------------------------------------

/** Verified, live shops in the buyer's city or state, not the buyer's own, who allow being found. */
async function shopsNear(client: any, city: string, state: string, buyerId: string, service = false) {
  const values = [...new Set([...cityVariants(city), ...cityVariants(state)])];
  const pages = await Promise.all(values.map(value =>
    listAll<any>(nextToken => client.models.Storefront.storefrontsByCity({ city: value }, { limit: 100, nextToken }))));
  const byOwner = new Map<string, any>();
  for (const shop of pages.flat()) {
    if (shop.status === 'LIVE' && shop.ownerId !== buyerId && !byOwner.has(shop.ownerId)) byOwner.set(shop.ownerId, shop);
  }
  const out: any[] = [];
  for (const shop of byOwner.values()) {
    if (out.length >= WANTED_RULES.maxSellersTold) break;
    const { data: owner } = await client.models.User.get({ id: shop.ownerId });
    const seller = publicSeller(owner);
    if (!seller?.verified || owner.privacyStorefrontSearch === false || (owner.lostDisputes ?? 0) > 0) continue;
    // A job only goes to shops that offer a service (a live service_work listing), not to every shop in town.
    if (service) {
      const listings = await listAll<any>(nextToken => client.models.Listing.listingsByStorefront({ storefrontId: shop.id }, { limit: 100, nextToken }));
      if (!listings.some((l: any) => l.active !== false && l.category === 'service_work')) continue;
    }
    out.push(shop);
  }
  return out;
}

/** The buyer posts (or re-posts) a request to Cleer shops near them. Shops are told once per request. */
export async function postWanted(client: any, sub: string, p: any, now = new Date()) {
  const item = cleanUserText(p?.item, 100);
  if (item.length < 2) fail('INVALID_ITEM', 'Say what you are looking for.');
  const city = cleanUserText(p?.area, 60);
  const state = cleanUserText(p?.state, 60).replace(/^FCT\s+/i, '');
  if (!cleanPlace(city) && !cleanPlace(state)) fail('INVALID_AREA', 'Choose your area first.');
  const budgetRaw = p?.budget == null || p?.budget === '' ? null : Math.round(Number(p.budget));
  if (budgetRaw != null && (!Number.isFinite(budgetRaw) || budgetRaw < WANTED_RULES.minPrice || budgetRaw > WANTED_RULES.maxPrice)) fail('INVALID_BUDGET', 'Enter a budget in naira, or leave it empty.');
  const kind = p?.kind === 'SERVICE' ? 'SERVICE' : 'PRODUCT';
  const spec = cleanSpec({ ...(typeof p?.spec === 'object' && p?.spec ? p.spec : {}), near: { lat: p?.latitude, lng: p?.longitude } });
  const at = now.toISOString();
  const mine = await openRequests(client, sub);
  let view = mine.find(r => itemKey(r.item) === itemKey(item));
  if (!view) {
    if (mine.length >= REQUEST_RULES.maxOpen) fail('TOO_MANY_REQUESTS', 'You have too many open requests. Close one you no longer need.');
    const row = { id: randomUUID(), ownerId: sub, item, area: city || state, shops: JSON.stringify([]), offers: JSON.stringify([]), status: 'OPEN', openedAt: at, version: 0, kind, spec: JSON.stringify(spec) };
    const r = await client.models.ProductRequest.create(row);
    if (r.errors?.length || !r.data) fail('REQUEST_UNAVAILABLE', 'We couldn’t save this request. Please try again.');
    view = requestView(row);
  }
  const sellers = await shopsNear(client, city, state, sub, kind === 'SERVICE');
  // Posting again with changed details ("Change what I asked for") keeps the request and its offers.
  const changed = p?.spec !== undefined || spec.near !== undefined;
  const updated = await change(client, sub, view.id, row => ({
    wanted: true, city: city || row.city || null, state: state || row.state || null, budget: budgetRaw ?? row.budget ?? null,
    postedAt: row.postedAt ?? at, sellersTold: Math.max(row.sellersTold ?? 0, sellers.length), kind,
    ...(changed || row.spec == null ? { spec: JSON.stringify(spec) } : {}),
  }));
  const { data: me } = await client.models.User.get({ id: sub });
  const buyer = publicSeller(me);
  const where = city || state;
  const budget = budgetRaw ?? (updated as any).budget;
  const details = specText((updated as any).spec ?? spec);
  const job = kind === 'SERVICE';
  // One notice per shop per request (a fixed id), so posting again never repeats it.
  for (const shop of sellers) {
    await createActivityRecord(client, shop.ownerId, 'AGREEMENT', job ? `A customer near you needs: ${item}` : `A buyer near you wants ${item}`,
      `${buyer?.name || (job ? 'A customer' : 'A buyer')}${buyer?.verified ? ' (ID verified)' : ''} in ${where} is looking for ${item}${details ? ` (${details})` : ''}${budget ? `, budget about ${money(budget)}` : ''}. ${job ? 'Reply with your price and when you can come.' : 'Reply with your price.'} They pay through Cleer, so you are paid for sure.`,
      `wanted:${view.id}`, undefined, undefined, `wanted-${view.id}-${shop.ownerId}`.slice(0, 120)).catch(() => null);
  }
  return { ...updated, sellersTold: sellers.length };
}

/** For a seller: open Wanted posts from buyers in their shop's city, newest first, with their own offer if any. */
export async function wantedNearMe(client: any, sub: string) {
  const { data: shops } = await client.models.Storefront.storefrontByOwner({ ownerId: sub });
  const shop = (shops ?? []).find((s: any) => s.ownerId === sub && s.status === 'LIVE');
  if (!shop) return { shopLive: false, posts: [] };
  const here = cleanPlace(shop.city ?? '');
  const shopAt = { lat: shop.nearbyLatitude ?? null, lng: shop.nearbyLongitude ?? null };
  const rows = await listAll<any>(nextToken => client.models.ProductRequest.productRequestsByStatus({ status: 'OPEN' }, { sortDirection: 'DESC', limit: 500, nextToken }));
  const near = rows.filter(r => r.wanted === true && r.ownerId !== sub && here && [cleanPlace(r.city ?? ''), cleanPlace(r.state ?? '')].includes(here));
  // Each buyer read once, a few at a time (up to hundreds of open posts), not a round trip per post one after another.
  const owners = new Map<string, any>();
  await mapLimit([...new Set(near.map(r => r.ownerId as string))], 10, async id => { owners.set(id, (await client.models.User.get({ id })).data); });
  const posts = [];
  for (const r of near) {
    const owner = owners.get(r.ownerId);
    const buyer = publicSeller(owner);
    const mine = offersOf(r).find(o => o.sellerId === sub);
    posts.push({ id: r.id, item: r.item, area: r.city || r.state || r.area, budget: r.budget ?? null, postedAt: r.postedAt ?? r.openedAt,
      kind: r.kind === 'SERVICE' ? 'SERVICE' : 'PRODUCT', details: specText(cleanSpec(r.spec)) || null, withinKm: withinKm(shopAt, cleanSpec(r.spec).near),
      buyerName: buyer?.name || 'A buyer', buyerVerified: !!buyer?.verified,
      myOffer: mine ? { price: mine.price, note: mine.note ?? null, when: mine.when ?? null, state: mine.state, agreementId: mine.state === 'ACCEPTED' ? mine.agreementId ?? null : null } : null });
    if (posts.length >= 50) break;
  }
  return { shopLive: true, shopCity: shop.city, posts };
}

/** A seller answers a Wanted post with a price (or changes their open offer). */
export async function makeOffer(client: any, sub: string, p: any, now = new Date()) {
  const { data: shops } = await client.models.Storefront.storefrontByOwner({ ownerId: sub });
  const shop = (shops ?? []).find((s: any) => s.ownerId === sub && s.status === 'LIVE');
  if (!shop) fail('SHOP_NOT_LIVE', 'Open your Cleer shop to answer buyers.');
  const { data: me } = await client.models.User.get({ id: sub });
  const seller = publicSeller(me);
  if (!seller?.verified || !sellerMayAcceptOrders(me)) fail('NOT_VERIFIED', 'Verify your ID to answer buyers.');
  if (!(await sellerPayoutDestination(client, sub))) fail('SELLER_NO_PAYOUT', 'Add a payout bank first, so you can be paid.');
  const price = Math.round(Number(p?.price));
  if (!Number.isFinite(price) || price < WANTED_RULES.minPrice || price > WANTED_RULES.maxPrice) fail('INVALID_AMOUNT', 'Enter your price in naira.');
  const note = cleanUserText(p?.note, WANTED_RULES.noteMax) || null;
  // For a job: when the provider can come ("today, 4 PM"), in their words.
  const when = cleanUserText(p?.when, WANTED_RULES.whenMax) || null;
  const here = cleanPlace(shop.city ?? '');
  let owner = '', item = '';
  const load = async (id: unknown) => {
    if (typeof id !== 'string' || !/^[a-zA-Z0-9-]{1,64}$/.test(id)) fail('NOT_FOUND', 'Request not found.');
    const row = await getRow(client, id);
    if (!row || row.status !== 'OPEN' || row.wanted !== true || row.ownerId === sub ||
      ![cleanPlace(row.city ?? ''), cleanPlace(row.state ?? '')].includes(here)) fail('NOT_FOUND', 'This request has closed.');
    owner = row.ownerId; item = row.item;
    return row;
  };
  let isNew = false;
  await change(client, sub, p?.id, row => {
    const offers = offersOf(row);
    const mine = offers.find(o => o.sellerId === sub);
    if (mine && mine.state !== 'OPEN') fail('OFFER_CLOSED', 'The buyer already answered your offer.');
    const facts = { sellerTrust: Number.isFinite(seller.trust) ? seller.trust : null, shopCity: shop.city ?? null,
      pickup: shop.offerPickup === true, courier: shop.courierReady === true, when: row.kind === 'SERVICE' ? when : null,
      parcel: row.kind !== 'SERVICE' && shop.courierReady === true && typeof p?.parcel === 'string' && OFFER_PARCELS[p.parcel] ? p.parcel as string : null };
    if (mine) Object.assign(mine, { price, note, at: now.toISOString(), ...facts });
    else {
      if (offers.length >= WANTED_RULES.maxOffers) fail('TOO_MANY_OFFERS', 'This buyer has enough offers already.');
      isNew = true;
      offers.push({ id: randomUUID(), sellerId: sub, storeName: String(shop.name ?? seller.name).slice(0, 80), handle: shop.handle, price, note,
        at: now.toISOString(), state: 'OPEN', sellerVerified: true, sellerCompleted: seller.completed ?? 0, ...facts });
    }
    return { offers: JSON.stringify(offers) };
  }, load);
  await createActivityRecord(client, owner, 'AGREEMENT', `${String(shop.name ?? 'A Cleer shop')} has ${item} for ${money(price)}`,
    `${isNew ? 'A verified Cleer shop answered' : 'A shop changed its price for'} your request${note ? `: “${note}”` : '.'} Open Find a product to see the offer. If you take it, your money is held safely until you receive it.`,
    'find:requests').catch(() => null);
  return { ok: true };
}

/** The buyer takes an offer: a deal is made at the shop's price, already accepted by the shop, for the buyer to pay. */
export async function acceptOffer(client: any, sub: string, p: any, now = new Date()) {
  let picked: Offer | undefined, item = '';
  const row = await ownRow(client, sub, p?.id);
  if (row.status !== 'OPEN') fail('CLOSED', 'This request is closed.');
  picked = offersOf(row).find(o => o.id === p?.offerId);
  if (!picked) fail('NOT_FOUND', 'Offer not found.');
  if (picked.state === 'ACCEPTED' && picked.agreementId) return { agreementId: picked.agreementId };
  if (picked.state !== 'OPEN') fail('OFFER_CLOSED', 'This offer is no longer open.');
  item = row.item;
  const { data: seller } = await client.models.User.get({ id: picked.sellerId });
  if (!sellerMayAcceptOrders(seller) || !publicSeller(seller)?.verified) fail('SELLER_UNAVAILABLE', 'This shop can’t take orders right now.');
  // Report and block: no new deal between two people when either has blocked the other.
  await assertNotBlocked(client, sub, picked.sellerId);
  const dest = await sellerPayoutDestination(client, picked.sellerId);
  if (!dest) fail('SELLER_NO_PAYOUT', 'This shop can’t take payments right now.');
  const code = randomUUID().replace(/-/g, '').slice(0, 12).toUpperCase();
  const at = now.toISOString();
  // Goods from a shop couriers collect from, with the parcel size the shop gave: the deal carries the pickup address and
  // parcel, so the buyer picks a courier and pays for it with the item, and the courier is booked when the payment lands.
  const parcel = row.kind === 'SERVICE' || !picked.parcel ? null : OFFER_PARCELS[picked.parcel];
  let courier: Record<string, unknown> = {};
  if (parcel) {
    const { data: shops } = await client.models.Storefront.storefrontByOwner({ ownerId: picked.sellerId });
    const shop = (shops ?? []).find((s: any) => s.ownerId === picked!.sellerId && s.status === 'LIVE');
    if (shop?.courierReady === true && shop.pickupPlace) {
      courier = { deliveryPickup: shop.pickupPlace, deliveryParcel: JSON.stringify(parcel), deliveryParcelConfirmed: true };
    }
  }
  // The shop's offer is its acceptance, so the buyer pays next, as with a listing in their shop.
  const { data: a, errors } = await client.models.Agreement.create({
    shortCode: `${code.slice(0, 4)}-${code.slice(4, 8)}-${code.slice(8)}`, amount: picked.price, currency: 'NGN', disbursementType: 'ONE_TIME',
    category: row.kind === 'SERVICE' ? 'service_work' : 'physical_goods', description: picked.note ? `${item} · ${picked.note}`.slice(0, 300) : item,
    participants: [sub, picked.sellerId], initiatorId: sub, initiatorRole: 'SENDER', senderId: sub, recipientId: picked.sellerId,
    recipientAccountNumber: dest.accountNumber, recipientBankCode: dest.bankCode,
    status: 'AWAITING_FUNDING', ...preAccepted(now.getTime()), ...courier, lastUpdatedBy: sub, createdAt: at,
  } as any);
  if (errors?.length || !a) fail('CHECKOUT_UNAVAILABLE', 'We could not make this deal. Try again.');
  const offerId = picked.id, price = picked.price, sellerId = picked.sellerId;
  await change(client, sub, row.id, r => {
    const offers = offersOf(r);
    const o = offers.find(x => x.id === offerId);
    if (o) Object.assign(o, { state: 'ACCEPTED', agreementId: a.id });
    return { offers: JSON.stringify(offers) };
  });
  await createActivityRecord(client, sellerId, 'AGREEMENT', `Your offer was taken: ${item}`,
    `The buyer took your offer of ${money(price)}. They pay through Cleer next; you deliver once it is paid, and Cleer pays you when they receive it.`,
    a.id, money(price), item).catch(() => null);
  return { agreementId: a.id, courier: 'deliveryPickup' in courier };
}

/** The buyer says no thanks to an offer. The shop is not told why. */
export async function declineOffer(client: any, sub: string, p: any) {
  return change(client, sub, p?.id, row => {
    const offers = offersOf(row);
    const o = offers.find(x => x.id === p?.offerId);
    if (!o || o.state !== 'OPEN') return null;
    o.state = 'DECLINED';
    return { offers: JSON.stringify(offers) };
  });
}

/**
 * Cleer asks a shop for the buyer. The shop and its number come from a Google search Cleer made (never from the
 * app), the buyer's words are cleaned, and every limit is checked before anything is recorded or sent. [send] hands
 * the question to the WhatsApp assistant, which sends the approved template.
 */
export async function askShopForBuyer(client: any, sub: string, p: any, deps: {
  store: Pick<ShopAskStore, 'template' | 'shop' | 'stopped'>;
  limit(name: string, subject: string, max: number, windowSec: number): Promise<boolean>;
  send(ask: { number: string; shopName: string; item: string; area: string | null; requestId: string; ownerId: string; shopKey: string }): Promise<void>;
}, now = new Date()) {
  if (!(await deps.store.template())) fail('NOT_AVAILABLE', 'Cleer can’t ask shops for you yet. Ask on WhatsApp yourself.');
  const item = askItem(cleanUserText(p?.item, 100));
  if (item.length < 2) fail('INVALID_ITEM', 'Say what you are looking for.');
  const area = cleanUserText(p?.area, 60) || null;
  const shop = await deps.store.shop(p?.placeId);
  if (!shop) fail('SHOP_UNKNOWN', 'Search again, then ask this shop.');
  if (await deps.store.stopped(shop.phone)) fail('SHOP_OPTED_OUT', 'This shop has asked Cleer not to message it. Call them or ask on WhatsApp yourself.');
  const key = shopKey(shop.name, shop.phone);
  const mine = await openRequests(client, sub);
  const before = mine.find(r => itemKey(r.item) === itemKey(item))?.shops.find(s => s.key === key);
  if (before?.cleerAskedAt && !before.cleerFailed && Date.parse(before.cleerAskedAt) > now.getTime() - RULES.shopAsk.sameShopHours * 3_600_000) {
    fail('ALREADY_ASKED', 'Cleer has already asked this shop for you. We’ll tell you when they reply.');
  }
  if (!(await deps.limit('shopAskBuyer', sub, RULES.shopAsk.perBuyerDay, 86_400))) fail('TOO_MANY', 'Cleer has asked enough shops for you today. Ask on WhatsApp yourself, or try again tomorrow.');
  if (!(await deps.limit('shopAskShop', shop.phone, RULES.shopAsk.perShopDay, 86_400))) fail('SHOP_BUSY', 'This shop has had enough questions from Cleer today. Call them or ask on WhatsApp yourself.');
  if (!(await deps.limit('shopAskAll', 'all', RULES.shopAsk.allDay, 86_400))) fail('NOT_AVAILABLE', 'Cleer can’t ask more shops today. Ask on WhatsApp yourself.');
  const view = await recordAsk(client, sub, { item, area, shop: { name: shop.name, phone: shop.phone, mapUrl: p?.mapUrl } }, now, true);
  try {
    await deps.send({ number: shop.phone, shopName: shop.name, item, area, requestId: view!.id, ownerId: sub, shopKey: key });
  } catch {
    return await markShopAsk(client, { requestId: view!.id, ownerId: sub, shopKey: key }, { failed: true }) ?? view;
  }
  return view;
}

/**
 * What came of a question Cleer sent: the shop's answer, its words when they were not a plain yes or no, or that the
 * message could not be sent. Only the request the question was recorded on is touched, and only that shop's row.
 * Returns null when the request is gone or closed, so a late reply changes nothing.
 */
export async function markShopAsk(client: any, ask: { requestId: string; ownerId: string; shopKey: string },
  result: { verdict?: 'HAS_IT' | 'NO'; reply?: string; failed?: boolean }, now = new Date()) {
  let item = '', name = '', done = false;
  const view = await change(client, ask.ownerId, ask.requestId, row => {
    done = false;
    if (row.status !== 'OPEN') return null;
    const shops = shopsOf(row);
    const shop = shops.find(s => s.key === ask.shopKey);
    if (!shop || !shop.cleerAskedAt) return null;
    item = row.item; name = shop.name; done = true;
    if (result.failed) shop.cleerFailed = true;
    else {
      // A deal already set up with this shop keeps its "has it"; a reply never undoes what the buyer did.
      if (result.verdict && !shop.agreementId) shop.state = result.verdict;
      shop.reply = result.reply ? cleanUserText(result.reply, RULES.shopAsk.replyMax) || null : null;
      shop.repliedAt = now.toISOString();
    }
    return { shops: JSON.stringify(shops) };
  }, async id => {
    const row = await getRow(client, String(id));
    return row && row.ownerId === ask.ownerId ? row : { status: 'GONE' };
  }).catch(() => null);
  if (!done || !view) return null;
  if (!result.failed) {
    const heading = result.verdict === 'HAS_IT' ? `${name} has it` : result.verdict === 'NO' ? `${name} doesn’t have it` : `${name} replied`;
    const text = result.verdict === 'HAS_IT' ? `${name} says they have ${item}. Set up payment through Cleer, and your money is held safely until you get it.`
      : result.verdict === 'NO' ? `${name} says they don’t have ${item}. Ask another shop.`
      : `${name} answered about ${item}. See what they said.`;
    await createActivityRecord(client, ask.ownerId, 'AGREEMENT', heading, text, 'find:requests').catch(() => undefined);
  }
  return view;
}
