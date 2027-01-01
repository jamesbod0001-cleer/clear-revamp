import { createHash, randomBytes } from 'node:crypto';
import { mapLimit } from './map-limit';
import { fail } from './auth.utils';
import { listAll } from './list-all';
import { RULES } from './rules';

/**
 * Bring buyers (design Bring-1..4). A seller tells past customers about Cleer from their own WhatsApp: Cleer never
 * sends the message and never hands out a phone number. Each message carries a token on the shop link, so the
 * seller sees who opened it and who paid. New buyers who complete a deal through the seller's links or shop count
 * toward the seller's rewards. The amounts are example figures (RULES.bringBuyers); the fee-free sales are counted
 * but not granted yet.
 */
const R = RULES.bringBuyers;
const DAY = 86_400_000;
export const BRING_ACTIONS = ['bringStatus', 'bringCustomers', 'bringTell', 'bringNudge'] as const;

type Row = Record<string, any>;
const firstName = (u: Row | null | undefined) => String(u?.legalFirstName ?? u?.firstName ?? '').trim().split(' ')[0] || 'A customer';
export const bringCustomerId = (sellerId: string, buyerId: string) => createHash('sha256').update(`bring|${sellerId}|${buyerId}`).digest('hex').slice(0, 24);
export const BRING_TOKEN = /^[A-Za-z0-9_-]{12}$/;

/**
 * Someone the seller picked from their phone's contacts. Only a first name and the app's own reference come here: the
 * number stays on the phone, where the app opens that person's WhatsApp chat itself (Bring-2: "In your contacts").
 */
export function contactsPicked(raw: unknown): { ref: string; firstName: string }[] {
  if (!Array.isArray(raw)) return [];
  const out: { ref: string; firstName: string }[] = [];
  const seen = new Set<string>();
  for (const c of raw.slice(0, R.tellPerDay)) {
    const ref = String((c as Row)?.ref ?? '');
    if (!/^[A-Za-z0-9]{1,16}$/.test(ref) || seen.has(ref)) continue;
    seen.add(ref);
    const first = String((c as Row)?.firstName ?? '').normalize('NFC').replace(/[^\p{L}\p{M}'’ -]/gu, ' ').trim().split(/\s+/)[0] ?? '';
    out.push({ ref, firstName: first.slice(0, 30) || 'A customer' });
  }
  return out;
}

const sellerDeals = (client: any, sub: string) =>
  listAll<Row>(nextToken => client.models.Agreement.agreementsBySellerAndDate({ recipientId: sub }, { sortDirection: 'DESC', limit: 200, nextToken }));

/** Buyers whose account opened shortly before their first completed deal with this seller through a link or the shop. */
export function newBuyers(deals: Row[], accounts: Map<string, Row>, sellerId: string) {
  const first = new Map<string, Row>();
  for (const a of deals) {
    // A buyer who paid without an account (guest-deal.ts) never counts toward a seller's rewards.
    if (a.status !== 'RELEASED' || !a.senderId || a.senderId === sellerId || String(a.senderId).startsWith('guest-') || (!a.paymentLinkId && !a.storefrontListingId)) continue;
    const prior = first.get(a.senderId);
    if (!prior || String(a.createdAt) < String(prior.createdAt)) first.set(a.senderId, a);
  }
  const out: { buyerId: string; agreementId: string; at: string }[] = [];
  for (const [buyerId, a] of first) {
    const opened = Date.parse(accounts.get(buyerId)?.createdAt ?? '');
    if (Number.isFinite(opened) && Date.parse(a.createdAt) - opened <= R.newBuyerWindowDays * DAY) out.push({ buyerId, agreementId: a.id, at: a.updatedAt ?? a.createdAt });
  }
  return out.sort((x, y) => y.at.localeCompare(x.at));
}

/** Where a seller stands: new buyers so far, how many until the next milestone, and the fee-free sales earned. */
export function bringProgress(count: number) {
  const toward = count % R.milestoneBuyers;
  const milestones = Math.floor(count / R.milestoneBuyers);
  return { newBuyers: count, milestone: R.milestoneBuyers, toward, toNext: R.milestoneBuyers - toward, milestones,
    feeFreeEarned: count * R.firstSaleFreeSales + milestones * R.milestoneFreeSales, rewardsOpen: false };
}

async function accountsOf(client: any, ids: Iterable<string>) {
  const out = new Map<string, Row>();
  const unique = [...new Set(ids)];
  const found = await mapLimit(unique, 8, async id => (await client.models.User.get({ id })).data);
  unique.forEach((id, i) => { if (found[i]) out.set(id, found[i]); });
  return out;
}

/** Past customers the seller may tell: anyone who paid them or started an order, minus closed accounts and people who turned shop messages off. */
async function customers(client: any, sub: string, deals: Row[], now: number) {
  const by = new Map<string, { orders: number; lastAt: string; started: boolean }>();
  for (const a of deals) {
    if (!a.senderId || a.senderId === sub) continue;
    const c = by.get(a.senderId) ?? { orders: 0, lastAt: '', started: false };
    if (a.fundedAt) c.orders += 1; else c.started = true;
    if (String(a.createdAt) > c.lastAt) c.lastAt = String(a.createdAt);
    by.set(a.senderId, c);
  }
  const accounts = await accountsOf(client, by.keys());
  const invites = await listAll<Row>(nextToken => client.models.BringInvite.bringInvitesBySeller({ sellerId: sub }, { sortDirection: 'DESC', limit: 200, nextToken }));
  const toldAt = new Map<string, string>();
  for (const i of invites) if (String(i.sentAt) > (toldAt.get(i.buyerId) ?? '')) toldAt.set(i.buyerId, i.sentAt);
  const rows = [];
  for (const [buyerId, c] of by) {
    const u = accounts.get(buyerId);
    if (!u || u.shopRemindersOff === true || ['FROZEN', 'CLOSED'].includes(u.accountStatus ?? '')) continue;
    const told = toldAt.get(buyerId) ?? null;
    rows.push({ buyerId, id: bringCustomerId(sub, buyerId), firstName: firstName(u), orders: c.orders, lastAt: c.lastAt,
      kind: c.orders > 0 ? 'BOUGHT' : 'STARTED', toldAt: told,
      canTell: !told || now - Date.parse(told) >= R.tellAgainDays * DAY });
  }
  rows.sort((a, b) => b.orders - a.orders || b.lastAt.localeCompare(a.lastAt));
  return { rows, invites, accounts };
}

export async function bringAction(client: any, me: Row, sub: string, action: (typeof BRING_ACTIONS)[number], p: Row, nowIso: string): Promise<unknown> {
  const now = Date.parse(nowIso);
  const deals = await sellerDeals(client, sub);
  switch (action) {
    // Bring-1 and Bring-4: progress toward rewards, and what happened to each message sent in the last 30 days.
    case 'bringStatus': {
      const buyerIds = deals.map(a => a.senderId).filter(Boolean);
      const accounts = await accountsOf(client, buyerIds);
      const fresh = newBuyers(deals, accounts, sub);
      const freshIds = new Set(fresh.map(f => f.buyerId));
      const since = new Date(now - R.resultsDays * DAY).toISOString();
      const invites = await listAll<Row>(nextToken => client.models.BringInvite.bringInvitesBySeller({ sellerId: sub, sentAt: { ge: since } }, { sortDirection: 'DESC', limit: 200, nextToken }))
        .then(rows => rows.filter(i => String(i.sentAt) >= since).sort((x, y) => String(y.sentAt).localeCompare(String(x.sentAt))));
      const results = invites.map(i => {
        const paid = deals.filter(a => a.senderId === i.buyerId && a.fundedAt && a.fundedAt >= i.sentAt).sort((x, y) => String(x.fundedAt).localeCompare(String(y.fundedAt)))[0];
        return { id: i.id, firstName: i.firstName ?? 'A customer', sentAt: i.sentAt, openedAt: i.openedAt ?? null, nudged: !!i.nudgedAt,
          state: paid ? 'PAID' : i.openedAt ? 'OPENED' : 'SENT', amount: paid?.amount ?? null, agreementId: paid?.id ?? null,
          newBuyer: freshIds.has(i.buyerId), canNudge: !paid && !i.nudgedAt };
      });
      return { ...bringProgress(fresh.length), told: results.length, opened: results.filter(r => r.state !== 'SENT').length,
        paid: results.filter(r => r.state === 'PAID').length, results };
    }
    // Bring-2: who the seller can tell. First names only; never a phone number.
    case 'bringCustomers': {
      const { rows } = await customers(client, sub, deals, now);
      return { customers: rows.map(({ buyerId: _b, ...r }) => r) };
    }
    // Bring-2 → send: one token per customer. The app opens WhatsApp once per customer with the link carrying it.
    case 'bringTell': {
      const { data: [store] } = await client.models.Storefront.storefrontByOwner({ ownerId: sub });
      if (!store || store.status !== 'LIVE') fail('NO_STOREFRONT', 'Open your shop first, so your customers have a page to visit.');
      const wanted = new Set<string>(Array.isArray(p.ids) ? p.ids.map(String) : []);
      const contacts = contactsPicked(p.contacts);
      if (!wanted.size && !contacts.length) fail('NOTHING_PICKED', 'Pick at least one customer.');
      const { rows, invites } = await customers(client, sub, deals, now);
      const today = invites.filter(i => now - Date.parse(i.sentAt) < DAY).length;
      const picked = rows.filter(r => wanted.has(r.id));
      const room = Math.max(0, R.tellPerDay - today);
      if ((picked.length || contacts.length) && !room) fail('TOO_MANY', 'You’ve told enough people today. Try again tomorrow.');
      const sent = [], skipped = [];
      for (const r of picked) {
        if (!r.canTell || sent.length >= room) { skipped.push(r.id); continue; }
        const token = randomBytes(9).toString('base64url');
        const { data, errors } = await client.models.BringInvite.create({ sellerId: sub, buyerId: r.buyerId, firstName: r.firstName, token, sentAt: nowIso });
        if (errors?.length || !data) fail('SAVE_FAILED', 'We could not prepare your messages. Try again.');
        sent.push({ id: r.id, inviteId: data.id, firstName: r.firstName, token });
      }
      // From the phone's contacts: not Cleer customers yet, so each gets its own made-up buyer reference. Opens count;
      // the message goes to their own chat from the seller's WhatsApp.
      for (const c of contacts) {
        if (sent.length >= room) { skipped.push(c.ref); continue; }
        const token = randomBytes(9).toString('base64url');
        const { data, errors } = await client.models.BringInvite.create({ sellerId: sub, buyerId: `contact-${randomBytes(9).toString('hex')}`, firstName: c.firstName, token, sentAt: nowIso });
        if (errors?.length || !data) fail('SAVE_FAILED', 'We could not prepare your messages. Try again.');
        sent.push({ id: c.ref, inviteId: data.id, firstName: c.firstName, token, contact: true });
      }
      return { handle: store.handle, storeName: store.name, sent, skipped };
    }
    // Bring-4 → Nudge: the seller may send one more message to someone who hasn't paid. Once only.
    case 'bringNudge': {
      const { data: i } = await client.models.BringInvite.get({ id: String(p.id ?? '') });
      if (!i || i.sellerId !== sub) fail('NOT_FOUND', 'We could not find that message.');
      if (i.nudgedAt) fail('ALREADY_NUDGED', 'You’ve already reminded them once.');
      if (deals.some(a => a.senderId === i.buyerId && a.fundedAt && a.fundedAt >= i.sentAt)) fail('ALREADY_PAID', 'They’ve already paid you.');
      const { data: [store] } = await client.models.Storefront.storefrontByOwner({ ownerId: sub });
      if (!store || store.status !== 'LIVE') fail('NO_STOREFRONT', 'Open your shop first, so your customers have a page to visit.');
      await client.models.BringInvite.update({ id: i.id, nudgedAt: nowIso });
      return { handle: store.handle, storeName: store.name, firstName: i.firstName, token: i.token };
    }
  }
  void me;
  return fail('UNKNOWN_ACTION');
}

/** Public: a customer opened the shop from a seller's message. Counted once, and only for that seller's own shop. */
export async function bringOpened(client: any, handle: unknown, token: unknown, nowIso: string) {
  const h = typeof handle === 'string' ? handle.toLowerCase() : '';
  if (!/^[a-z0-9-]{3,24}$/.test(h) || typeof token !== 'string' || !BRING_TOKEN.test(token)) return { recorded: false };
  const { data: [invite] } = await client.models.BringInvite.bringInviteByToken({ token });
  if (!invite || invite.openedAt) return { recorded: false };
  const { data: [store] } = await client.models.Storefront.storefrontByHandle({ handle: h });
  if (!store || store.ownerId !== invite.sellerId) return { recorded: false };
  await client.models.BringInvite.update({ id: invite.id, openedAt: nowIso });
  return { recorded: true };
}
