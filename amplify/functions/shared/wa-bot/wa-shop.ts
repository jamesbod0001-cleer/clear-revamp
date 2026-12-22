import { commerceRequest, commerceTurn, type CommerceDeps } from './commerce-assistant';
import { parseAmount } from './create-flow';
import { avaLowest, listingFloors, livePrice } from './listing-floor';
import type { WaSession } from './store';

/**
 * The seller's side of "Sell on WhatsApp" in the app (prototype v2 overlays ws0, ws1, ws4, ws5, ws6, ws13), served by
 * storefront-action as the shop's owner:
 *   waShop      — the home: is Ava answering, the one thing to do next (an order to pack, a buyer's offer), the items
 *                 Ava sells with their number left and lowest price, and Ava's settings.
 *   waShopSet   — Ava's settings: answering on/off (the chat's PAUSE AVA / RESUME), may buyers bargain, biggest discount.
 *   waTestAva   — the seller writes as a pretend buyer and gets the reply the Cleer chat would give for their shop.
 * Nothing here moves money. Offers are still answered in the Cleer chat (ACCEPT / COUNTER / DECLINE, shop-orders.ts).
 */
type Row = Record<string, any>;

/** The discounts a seller may let Ava give, in percent (prototype v2 ws5). */
export const WA_SHOP_DISCOUNTS = [0, 5, 10, 15] as const;
export type ShopAvaSettings = { bargain: boolean; maxDiscountPct: number };
export const DEFAULT_SHOP_SETTINGS: ShopAvaSettings = { bargain: true, maxDiscountPct: 10 };

export interface SettingsStore {
  avaPaused(storefrontId: string): Promise<boolean>;
  setAvaPaused(storefrontId: string, on: boolean): Promise<void>;
  shopSettings(storefrontId: string): Promise<Row | null>;
  setShopSettings(storefrontId: string, settings: Record<string, unknown>): Promise<void>;
  record(id: string): Promise<Row | null>;
}

/** How Ava sells for this shop; the defaults where the seller has chosen nothing. */
export async function shopAvaSettings(wa: Pick<SettingsStore, 'shopSettings'>, storefrontId: string): Promise<ShopAvaSettings> {
  const row = await wa.shopSettings(storefrontId);
  return {
    bargain: typeof row?.bargain === 'boolean' ? row.bargain : DEFAULT_SHOP_SETTINGS.bargain,
    maxDiscountPct: (WA_SHOP_DISCOUNTS as readonly number[]).includes(row?.maxDiscountPct) ? row!.maxDiscountPct : DEFAULT_SHOP_SETTINGS.maxDiscountPct,
  };
}

const refuse = (code: string, message: string): never => { const e = new Error(`${code}|${message}`); e.name = code; throw e; };

/** waShopSet: only the fields sent change. avaOn is the chat's PAUSE AVA / RESUME for the same shop. */
export async function setShopAva(wa: SettingsStore, storefrontId: string, p: Row) {
  const now = await shopAvaSettings(wa, storefrontId);
  const next = { ...now };
  if (Object.hasOwn(p, 'bargain')) { if (typeof p.bargain !== 'boolean') refuse('INVALID_SETTING', 'Choose on or off.'); next.bargain = p.bargain; }
  if (Object.hasOwn(p, 'maxDiscountPct')) {
    if (!(WA_SHOP_DISCOUNTS as readonly number[]).includes(p.maxDiscountPct)) refuse('INVALID_SETTING', 'Choose 0%, 5%, 10% or 15%.');
    next.maxDiscountPct = p.maxDiscountPct;
  }
  if (Object.hasOwn(p, 'avaOn')) { if (typeof p.avaOn !== 'boolean') refuse('INVALID_SETTING', 'Choose on or off.'); await wa.setAvaPaused(storefrontId, !p.avaOn); }
  if (next.bargain !== now.bargain || next.maxDiscountPct !== now.maxDiscountPct) await wa.setShopSettings(storefrontId, next);
  return { avaOn: !(await wa.avaPaused(storefrontId)), settings: next };
}

/** The latest offer waiting on this seller's answer (shop-orders.ts keeps it 48 hours), or null. */
export async function waitingOffer(wa: Pick<SettingsStore, 'record'>, ownerId: string) {
  const ref = (await wa.record(`WAOFFERLAST#${ownerId}`))?.ref;
  if (typeof ref !== 'string' || !/^[A-Z0-9]{6}$/.test(ref)) return null;
  const o = await wa.record(`WAOFFER#${ref}`);
  if (!o || o.sellerId !== ownerId || o.status !== 'OPEN') return null;
  return { ref, title: String(o.title ?? '').slice(0, 80), price: Number(o.price), listPrice: Number(o.listPrice) };
}

/** Items Ava sells: active, a fixed price, not a bundle or an appointment. */
export function sellable(l: Row, now: number) {
  return l.active !== false && !(Array.isArray(l.bundleItems) && l.bundleItems.length) && !l.bookingStartsAt && livePrice(l, now) != null;
}

export interface HomeDeps {
  client: any;
  wa: SettingsStore;
  /** The owner's paid shop orders not handed to a rider yet (store-staff.ts staffOrders, as the owner). */
  toPack(ownerId: string): Promise<{ id: string; item: string }[]>;
  now?: number;
}

export async function waShopHome(d: HomeDeps, ownerId: string, store: Row | null) {
  if (!store) return { shop: null };
  const now = d.now ?? Date.now();
  const rows: Row[] = [];
  let nextToken: string | undefined;
  for (let i = 0; i < 3; i++) {
    const r = await d.client.models.Listing.listingsByStorefront({ storefrontId: store.id }, { limit: 100, nextToken });
    if (r?.errors?.length) throw new Error('READ_FAILED');
    rows.push(...(r?.data ?? []));
    nextToken = r?.nextToken ?? undefined;
    if (!nextToken) break;
  }
  const [floors, paused, settings, offer, pack] = await Promise.all([
    listingFloors(d.client, store.id), d.wa.avaPaused(store.id), shopAvaSettings(d.wa, store.id), waitingOffer(d.wa, ownerId),
    d.toPack(ownerId).catch(() => []),
  ]);
  const items = rows.filter(l => l.ownerId === ownerId && l.storefrontId === store.id && sellable(l, now))
    .sort((a, b) => String(b.createdAt ?? '').localeCompare(String(a.createdAt ?? '')))
    .map(l => ({ id: l.id, title: String(l.title ?? '').slice(0, 80), price: livePrice(l, now)!, stock: Number.isInteger(l.stock) ? l.stock : null,
      floor: floors[l.id] ?? null, photo: Array.isArray(l.photos) && typeof l.photos[0]?.key === 'string' ? l.photos[0].key : null }));
  return {
    shop: { id: store.id, handle: store.handle, name: store.name, status: store.status },
    avaOn: !paused, settings, items, offer,
    toPack: { count: pack.length, first: pack[0] ?? null },
  };
}

/** "Give me for 15000", "15k", "I fit pay 12,000", "offer 20000": the amount a pretend buyer offers, or null. */
export function testOfferAmount(text: string): number | null {
  const t = text.normalize('NFKC').trim().replace(/[.!?]+$/, '');
  const m = /(?:^|\b)(?:for|at|offer|pay|take|do|give me|last price)\s+(₦?\s*\d[\d,. ]*\s*(?:k|m|thousand)?(?:\s*naira)?)$/i.exec(t)
    ?? /^(₦?\s*\d[\d,. ]*\s*(?:k|m|thousand)?(?:\s*naira)?)$/i.exec(t);
  return m ? parseAmount(m[1]) : null;
}

export interface TestDeps { client: any; base: string; wa: Pick<SettingsStore, 'avaPaused'> & Partial<Pick<SettingsStore, 'shopSettings'>>; rank?: CommerceDeps['rank']; now?: number }
export type TestTurn = { reply: string; note?: { kind: 'belowFloor' | 'atFloor' | 'noFloor'; floor?: number; price?: number }; session: WaSession | null };

/**
 * One message of the private test chat (prototype v2 ws6). Product questions get the reply a buyer of this shop gets
 * in the Cleer chat (commerce-assistant.ts, as a buyer who is not signed in). An offer gets Ava's answer today: she
 * never agrees a price herself, the offer goes to the seller. `note` tells the seller, and only the seller, how the
 * offer sits against their lowest price. Nothing is sent to anyone.
 */
export async function testAvaTurn(d: TestDeps, store: Row, text: string, session: WaSession | null): Promise<TestTurn> {
  const now = d.now ?? Date.now();
  const words = String(text ?? '').replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, 200);
  if (!words) return { reply: 'Write a message as a buyer would, for example “Do you have white sneakers?”.', session };
  if (store.status !== 'LIVE') return { reply: 'Ava starts answering buyers when your shop is live. Turn Ava on first, then try again.', session };
  const scoped: WaSession = { step: 'shop_scope', draft: { ...(session?.step === 'shop_scope' ? session.draft : {}), handle: store.handle } };
  const amount = testOfferAmount(words);
  if (amount != null) {
    const ids = Array.isArray(scoped.draft?.items) ? scoped.draft!.items as string[] : [];
    const { data: l } = ids.length ? await d.client.models.Listing.get({ id: ids[0] }) : { data: null };
    if (!l || l.ownerId !== store.ownerId || l.storefrontId !== store.id || !sellable(l, now)) {
      return { reply: 'Which item is your offer for? Ask about it first, then make your offer.', session: scoped };
    }
    const price = livePrice(l, now)!;
    if (amount >= price) return { reply: `${String(l.title).slice(0, 60)} is ₦${price.toLocaleString('en-NG')}. You can order it at that price.`, session: scoped };
    // The same rule as a real chat (shop-orders.ts): the lowest price, within the biggest discount.
    const pct = d.wa.shopSettings ? (await shopAvaSettings(d.wa as Pick<SettingsStore, 'shopSettings'>, store.id)).maxDiscountPct : null;
    const floor = avaLowest((await listingFloors(d.client, store.id))[l.id] ?? null, price, pct);
    const note: TestTurn['note'] = floor == null ? { kind: 'noFloor', price } : amount < floor ? { kind: 'belowFloor', floor, price } : { kind: 'atFloor', floor, price };
    return { reply: 'I can’t agree that price myself. I’ve asked the seller and will reply here.', note, session: scoped };
  }
  const request = commerceRequest(words, scoped) ?? commerceRequest(`shop ${store.handle} ${words}`, null);
  if (!request || request.kind !== 'shop' || request.handle !== store.handle) {
    return { reply: 'In this test, write as a buyer would: ask about an item, its price, delivery or returns.', session: scoped };
  }
  const r = await commerceTurn(request, null, { client: d.client, base: d.base, paused: id => d.wa.avaPaused(id), rank: d.rank, now: () => now });
  return { reply: r.text, session: r.session ?? scoped };
}
