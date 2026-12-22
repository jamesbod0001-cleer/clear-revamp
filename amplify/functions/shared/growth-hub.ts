import { listAll } from './list-all';
import { fail } from './auth.utils';

/**
 * Growth hub (seller): brand profile, tagged share links and what each link brought in.
 * A tag is the `src` on a shop link (/s/<handle>?src=ig-bio). Views are counted per shop, tag and Lagos day; orders
 * keep the deal id only, so a deal that is later cancelled or refunded drops out of the results by itself.
 */
export const TAG = /^[a-z0-9](?:[a-z0-9-]{0,22}[a-z0-9])?$/;
export const BRAND_LANGUAGES = ['English', 'Pidgin', 'Yorùbá', 'Igbo', 'Hausa'];
export const TONE_MAX = 80;
const DAY = 86_400_000;
const PAID = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED', 'DISPUTED'];

/** A tag from a link, or null when there is none or it is not a short slug (never an error: it is only analytics). */
export function shareTag(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  const t = value.trim().toLowerCase();
  return TAG.test(t) ? t : null;
}

/** The calendar day in Lagos (UTC+1, no daylight saving). */
export const lagosDay = (ms: number) => new Date(ms + 3_600_000).toISOString().slice(0, 10);

/** Adds one view of a live shop from a tagged link. Retries on a clash with another view; gives up quietly. */
export async function recordTagView(client: any, store: { id: string; ownerId: string }, tag: string, now = Date.now()) {
  const day = lagosDay(now), id = `${store.id}#${tag}#${day}`;
  for (let attempt = 0; attempt < 3; attempt++) {
    const { data: row } = await client.models.ShareTagDay.get({ id });
    if (!row) {
      const made = await client.models.ShareTagDay.create({ id, storefrontId: store.id, ownerId: store.ownerId, tag, day, views: 1 });
      if (made.data && !made.errors?.length) return true;
      continue; // another view made the row first
    }
    const count = Number(row.views ?? 0);
    const r = await client.graphql({
      query: 'mutation CountTagView($input: UpdateShareTagDayInput!, $condition: ModelShareTagDayConditionInput) { updateShareTagDay(input: $input, condition: $condition) { id } }',
      variables: { input: { id, views: count + 1 }, condition: { views: { eq: count } } },
    }).catch((e: any) => e);
    if (r?.data?.updateShareTagDay && !r.errors?.length) return true;
  }
  return false;
}

/** Remembers that this shop order came from a tagged link. Once per deal; a failure never stops the order. */
export async function recordTagOrder(client: any, agreementId: string, store: { id: string; ownerId: string }, tag: string, now = new Date().toISOString()) {
  const r = await client.models.ShareTagOrder.create({ id: agreementId, storefrontId: store.id, ownerId: store.ownerId, tag, createdAt: now }).catch(() => null);
  return !!r?.data;
}

const paid = (a: any) => !!a && !['CANCELLED', 'REJECTED'].includes(a.status) && (PAID.includes(a.status) || Number.isFinite(Date.parse(a.fundedAt ?? '')));

/** Views and paid orders per tag over the last [days] days. A cancelled or refunded deal is not counted as an order. */
export async function tagResults(client: any, storefrontId: string, now = Date.now(), days = 7) {
  const since = now - days * DAY;
  const [views, orders] = await Promise.all([
    listAll<any>(nextToken => client.models.ShareTagDay.shareTagDaysByStore({ storefrontId, day: { ge: lagosDay(since) } }, { limit: 500, nextToken })),
    listAll<any>(nextToken => client.models.ShareTagOrder.shareTagOrdersByStore({ storefrontId, createdAt: { ge: new Date(since).toISOString() } }, { limit: 500, nextToken })),
  ]);
  const byTag = new Map<string, { tag: string; views: number; orders: number; started: number }>();
  const row = (tag: string) => { if (!byTag.has(tag)) byTag.set(tag, { tag, views: 0, orders: 0, started: 0 }); return byTag.get(tag)!; };
  for (const v of views) if (v.storefrontId === storefrontId && v.day >= lagosDay(since)) row(v.tag).views += Number(v.views ?? 0);
  const shown = orders.filter(o => o.storefrontId === storefrontId && o.createdAt >= new Date(since).toISOString()).slice(0, 200);
  const deals = await Promise.all(shown.map(o => client.models.Agreement.get({ id: o.id }).then((r: any) => r.data).catch(() => null)));
  shown.forEach((o, i) => { const t = row(o.tag); t.started++; if (paid(deals[i])) t.orders++; });
  return [...byTag.values()].sort((a, b) => b.orders - a.orders || b.views - a.views || a.tag.localeCompare(b.tag));
}

/** The shop's orders in the last [days] days: paid, completed, their value and how many were refunded. */
export async function shopResults(client: any, sellerId: string, now = Date.now(), days = 7) {
  const since = new Date(now - days * DAY).toISOString();
  const rows = (await listAll<any>(nextToken => client.models.Agreement.agreementsBySellerAndDate(
    { recipientId: sellerId, createdAt: { ge: since } }, { filter: { storefrontListingId: { attributeExists: true } }, nextToken })))
    .filter(a => a.recipientId === sellerId && a.storefrontListingId && a.senderId !== sellerId && a.createdAt >= since);
  const paidRows = rows.filter(paid);
  return {
    days,
    paidOrders: paidRows.length,
    completedOrders: rows.filter(a => a.status === 'RELEASED').length,
    salesValue: Math.round(paidRows.reduce((n, a) => n + Number(a.amount ?? 0), 0) * 100) / 100,
    refunded: rows.filter(a => a.status === 'CANCELLED' && Number.isFinite(Date.parse(a.fundedAt ?? ''))).length,
  };
}

/** Tidies a brand profile from the app: a tone of up to 80 characters and languages from the fixed list. */
export function cleanBrand(p: any) {
  const tone = typeof p?.tone === 'string' ? p.tone.replace(/[\u0000-\u001f\u007f]/g, ' ').replace(/\s+/g, ' ').trim() : '';
  if (tone.length > TONE_MAX) fail('INVALID_TONE', `Describe how your shop sounds in ${TONE_MAX} characters or fewer.`);
  const asked = Array.isArray(p?.languages) ? p.languages : [];
  if (asked.some((l: unknown) => !BRAND_LANGUAGES.includes(String(l)))) fail('INVALID_LANGUAGE', 'Choose languages from the list.');
  const languages = BRAND_LANGUAGES.filter(l => asked.includes(l));
  if (!languages.length) fail('INVALID_LANGUAGE', 'Choose at least one language.');
  return { tone: tone || null, languages };
}

export async function brandProfile(client: any, ownerId: string) {
  const { data } = await client.models.GrowthBrand.get({ id: ownerId });
  return data ? { tone: data.tone ?? null, languages: data.languages ?? [], updatedAt: data.updatedAt ?? null } : null;
}

export async function saveBrand(client: any, ownerId: string, p: any, now = new Date().toISOString()) {
  const brand = cleanBrand(p);
  const row = { id: ownerId, ownerId, ...brand, updatedAt: now };
  const old = await client.models.GrowthBrand.get({ id: ownerId });
  const r = old.data ? await client.models.GrowthBrand.update(row) : await client.models.GrowthBrand.create(row);
  if (r.errors?.length || !r.data) fail('SAVE_FAILED', 'Your brand profile could not be saved. Try again.');
  return { tone: brand.tone, languages: brand.languages, updatedAt: now };
}
