import { createHash } from 'node:crypto';
import { mapLimit } from './map-limit';
import { listAll } from './list-all';
import { createActivityRecord } from './activity.utils';
import { withinRateLimit } from './rate-limit';

/**
 * Warm leads: people who showed interest in a seller's listing in the last 14 days and haven't bought since.
 * Built only from what Cleer already records (an unpaid checkout, a question, a restock alert). Page views are not
 * tracked. The seller sees a first name, the item and why; never a phone number or user id.
 */
const fail = (code: string, msg?: string): never => { const e = new Error(msg ? `${code}|${msg}` : code); e.name = code; throw e; };
const DAY = 86_400_000;
export const WARM_LEADS = { windowDays: 14, nudgesPerDay: 20, nudgeEveryDays: 7, shown: 50 } as const;

type Reason = 'CHECKOUT' | 'QUESTION' | 'RESTOCK';
type Signal = { buyerId: string; listingId: string; reason: Reason; at: string; agreementId?: string };

const leadId = (sellerId: string, buyerId: string, listingId: string) =>
  createHash('sha256').update(`${sellerId}|${buyerId}|${listingId}`).digest('hex').slice(0, 24);

async function signals(client: any, sellerId: string, now: number) {
  const since = new Date(now - WARM_LEADS.windowDays * DAY).toISOString();
  const orders = await listAll<any>(nextToken => client.models.Agreement.agreementsBySellerAndDate(
    { recipientId: sellerId, createdAt: { ge: since } }, { filter: { storefrontListingId: { attributeExists: true } }, nextToken }));
  // Latest purchase per buyer: anyone who paid after showing interest is no longer a lead.
  const paidAt = new Map<string, string>();
  for (const o of orders) {
    if (o.fundedAt && o.senderId) paidAt.set(o.senderId, [paidAt.get(o.senderId) ?? '', o.fundedAt].sort().at(-1)!);
  }
  const out: Signal[] = [];
  for (const o of orders) {
    if (!o.senderId || o.senderId === sellerId || o.fundedAt || o.createdAt < since) continue;
    if (o.status === 'AWAITING_FUNDING' || (o.status === 'CANCELLED' && !o.fundedAt)) {
      out.push({ buyerId: o.senderId, listingId: o.storefrontListingId, reason: 'CHECKOUT', at: o.createdAt,
        ...(o.status === 'AWAITING_FUNDING' ? { agreementId: o.id } : {}) });
    }
  }
  const { data: questions } = await client.models.ListingQuestion.questionsBySeller({ sellerId, createdAt: { ge: since } }, { limit: 500 });
  for (const q of questions ?? []) if (q.askerId !== sellerId && !q.hidden && q.createdAt >= since) out.push({ buyerId: q.askerId, listingId: q.listingId, reason: 'QUESTION', at: q.createdAt });
  const { data: [store] } = await client.models.Storefront.storefrontByOwner({ ownerId: sellerId });
  const listings = store ? await listAll<any>(nextToken => client.models.Listing.listingsByStorefront({ storefrontId: store.id }, { nextToken })) : [];
  for (const l of listings) {
    const { data: watches } = await client.models.RestockWatch.restockWatchesByListing({ listingId: l.id, requestedAt: { ge: since } }, { limit: 200 });
    for (const w of watches ?? []) if (w.state === 'WAITING' && w.buyerId !== sellerId && w.requestedAt >= since) out.push({ buyerId: w.buyerId, listingId: l.id, reason: 'RESTOCK', at: w.requestedAt });
  }
  return { store, listings, out: out.filter(s => !(paidAt.get(s.buyerId) && paidAt.get(s.buyerId)! > s.at)) };
}

/** One row per buyer and item, newest signal first. */
async function collect(client: any, sellerId: string, now: number) {
  const { store, listings, out } = await signals(client, sellerId, now);
  const titles = new Map(listings.map((l: any) => [l.id, l.title]));
  const best = new Map<string, Signal>();
  for (const s of out) {
    const key = `${s.buyerId}|${s.listingId}`;
    const prior = best.get(key);
    // An open checkout is the strongest signal; otherwise keep the newest.
    if (!prior || (s.reason === 'CHECKOUT' && prior.reason !== 'CHECKOUT') || (s.reason === prior.reason && s.at > prior.at)) best.set(key, s);
  }
  const rows = [...best.values()].sort((a, b) => b.at.localeCompare(a.at)).slice(0, WARM_LEADS.shown);
  return { store, titles, rows };
}

export async function warmLeads(client: any, sellerId: string, now = Date.now()) {
  const { titles, rows } = await collect(client, sellerId, now);
  const people = new Map<string, any>();
  await mapLimit([...new Set(rows.map(s => s.buyerId as string))], 8, async id => { people.set(id, (await client.models.User.get({ id })).data); });
  const leads = [];
  for (const s of rows) {
    const u = people.get(s.buyerId);
    if (!u || u.shopRemindersOff === true || ['FROZEN', 'CLOSED'].includes(u.accountStatus ?? '')) continue; // opted out: not shown, never reminded
    leads.push({ id: leadId(sellerId, s.buyerId, s.listingId), firstName: String(u.legalFirstName ?? u.firstName ?? 'A buyer').split(' ')[0],
      listingId: s.listingId, listingTitle: titles.get(s.listingId) ?? '', reason: s.reason, at: s.at });
  }
  return { leads };
}

/** Send one Cleer notification to a lead. At most once a week per lead and 20 a day per seller. */
export async function nudgeLead(client: any, sellerId: string, id: unknown, now = Date.now(), limit = withinRateLimit) {
  const { store, titles, rows } = await collect(client, sellerId, now);
  const s = rows.find(r => leadId(sellerId, r.buyerId, r.listingId) === id);
  if (!s || !store) fail('NOT_FOUND', 'This person is no longer a lead.');
  const { data: buyer } = await client.models.User.get({ id: s!.buyerId });
  if (!buyer || buyer.shopRemindersOff === true) fail('NOT_FOUND', 'This person is no longer a lead.');
  const lead = leadId(sellerId, s!.buyerId, s!.listingId);
  if (!(await limit('nudgeLead', lead, 1, WARM_LEADS.nudgeEveryDays * 86_400))) fail('ALREADY_REMINDED', 'You reminded them this week.');
  if (!(await limit('nudgeLeadSeller', sellerId, WARM_LEADS.nudgesPerDay, 86_400))) fail('TOO_MANY', 'You’ve sent today’s reminders. Try again tomorrow.');
  const item = titles.get(s!.listingId) ?? 'an item';
  const text = s!.agreementId
    ? `${store.name} is ready when you are. Your order for ${item} is waiting for payment through Cleer.`
    : `${store.name} reminded you about ${item}. Pay through Cleer when you’re ready.`;
  await createActivityRecord(client, s!.buyerId, 'AGREEMENT', `From ${store.name}`, text, s!.agreementId ?? `storefront:${store.handle}`);
  return { ok: true };
}
