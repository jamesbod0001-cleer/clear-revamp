import test from 'node:test';
import assert from 'node:assert/strict';
import { WhatsAppAssistant, type AssistantDeps } from '../functions/shared/wa-bot/assistant';
import type { WaSession } from '../functions/shared/wa-bot/store';
import { indexText, toolsRequest, toolsTurn, type Features, type ToolsDeps } from '../functions/shared/wa-bot/chat-tools';
import { inviteSellerToDeal, sellerInviteSms, SELLER_INVITE } from '../functions/shared/deal-invite';
import { parseCaption, photoConfirm, photoTurn, pictureKind, type PhotoDeps } from '../functions/shared/wa-bot/photo-listing';
import { orderRequest, orderTurn, type OrderDeps } from '../functions/shared/wa-bot/shop-orders';
import { lagosDay, runDailySummaries, summaryDue, summaryLine, type DailyDeps } from '../functions/shared/wa-bot/daily-summary';
import { commerceTurn } from '../functions/shared/wa-bot/commerce-assistant';
import { VendorService } from '../functions/vendor-ai/service';
import type { Store, Row, Key, Change } from '../functions/vendor-ai/store';

const NOW = Date.parse('2026-12-21T10:00:00Z');
const JPEG = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4, 5]);

/** A connected seller's chat: every reply is collected; deps are added per test. */
function chat(extra: Partial<AssistantDeps>, userId: string | null = 'seller-1') {
  let session: WaSession | null = null; const sent: any[] = []; let i = 0;
  const d: AssistantDeps = {
    store: { claim: async () => true, link: async () => userId ? { userId, linkedAt: '' } : null, linkNumber: async () => '', newLinkToken: async () => 'tok'.padEnd(22, 'x'),
      unlinkNumber: async () => {}, session: async () => session, saveSession: async (_n, s) => { session = s; }, clearSession: async () => { session = null; } },
    threads: { thread: async () => ({ status: 'AI' }), reply: async r => { sent.push(r); }, setAssistantState: async () => {} },
    deals: async () => [], deal: async () => null, act: async () => { throw Error('no writes'); }, limit: async () => true,
    webBase: 'https://testing.cleerpayments.com', now: () => NOW, ...extra,
  };
  const send = async (text: string, more: Record<string, unknown> = {}) => {
    await new WhatsAppAssistant(d).handle({ messageId: `m${++i}`, threadId: 't', number: '+2348031111111', name: 'Ada', text, ...more } as any);
    return sent.at(-1)?.text as string;
  };
  return { send, sent, get session() { return session; }, set session(s) { session = s; } };
}
const features = (tools: ToolsDeps = {}): Features => ({ sell: true, bank: true, find: false, commerce: true, pay: false, rider: false, photo: true, offers: true, tools });

// 1. ALL
test('ALL lists everything the chat can do, grouped, with the word to send', async () => {
  for (const w of ['ALL', 'menu all', 'Commands', 'wetin I fit do?']) assert.deepEqual(toolsRequest(w), { kind: 'index' });
  assert.equal(toolsRequest('all my deals please'), null);
  const text = indexText(features({ pickupCodes: async () => [], daily: async () => {}, vendor: async () => ({}) }));
  for (const heading of ['*Selling*', '*Buying*', '*Your shop*', '*Help*']) assert.match(text, new RegExp(heading.replace(/\*/g, '\\*')));
  for (const word of ['SELL', 'PICKUP', 'ORDER 2', 'DAILY ON', 'AVA OFF', 'POSTS', 'AGENT', 'STOP']) assert.ok(text.includes(word), word);
  // Switched-off services are not offered.
  assert.doesNotMatch(indexText(features()), /PICKUP|AVA OFF|DAILY ON/);
  const c = chat({});
  assert.match(await c.send('ALL'), /Everything you can do here/);
});

// 2. PICKUP
test('PICKUP shows the seller’s own code, only on the connected number and only once there is one', async () => {
  let codes = [{ shortCode: 'ABCD-1234', item: 'Ankara dress', code: '0472' }];
  const asked: string[] = [];
  const tools: ToolsDeps = { pickupCodes: async uid => { asked.push(uid); return codes; } };
  const c = chat({ tools });
  const reply = await c.send('pickup code');
  assert.match(reply, /ABCD-1234 · Ankara dress: \*0472\*/);
  assert.deepEqual(asked, ['seller-1']);
  codes = [];
  assert.match(await c.send('PICKUP'), /No pickup code right now/);
  // A number with no Cleer account never reaches the codes.
  const stranger = chat({ tools }, null);
  assert.doesNotMatch(await stranger.send('PICKUP'), /\d{4}\*/);
  assert.equal(asked.length, 2);
});

// 3. Seller invite
test('a buyer’s deal invites a seller not on Cleer once, capped per number, never after STOP', async () => {
  const sms: string[] = [], tpl: any[] = [], claimed = new Set<string>(), counts = new Map<string, number>();
  let stopped = false, account = false;
  const deps = { hasAccount: async () => account, sendSms: async (_p: string, t: string) => { sms.push(t); }, stopped: async () => stopped,
    claim: async (k: string) => claimed.has(k) ? false : (claimed.add(k), true),
    limit: async (name: string, who: string, max: number) => { const k = name + who; counts.set(k, (counts.get(k) ?? 0) + 1); return counts.get(k)! <= max; } };
  const input = (dealId: string, phone = '+2348050000001') => ({ buyerId: 'buyer-1', dealId, phone, buyer: 'Ada', item: 'Ankara dress', amount: 25000, link: 'https://testing.cleerpayments.com/a/ABCD-1234' });
  assert.equal(await inviteSellerToDeal(deps, input('d1')), 'sms');
  assert.match(sms[0], /Ada wants to pay you ₦25,000 for Ankara dress/);
  assert.match(sms[0], /STOP/);
  assert.equal(await inviteSellerToDeal(deps, input('d1')), 'none', 'one invite per deal');
  assert.equal(sms.length, 1);
  assert.equal(await inviteSellerToDeal(deps, input('d2')), 'sms');
  assert.equal(await inviteSellerToDeal(deps, input('d3')), 'none', `at most ${SELLER_INVITE.perPhoneDay} a day to one number`);
  stopped = true;
  assert.equal(await inviteSellerToDeal(deps, input('d4', '+2348050000002')), 'none');
  assert.equal(claimed.has('seller-invite:d4'), false, 'a refused invite never uses up the deal’s one invite');
  stopped = false; account = true;
  assert.equal(await inviteSellerToDeal(deps, input('d5', '+2348050000003')), 'app');
  account = false;
  assert.equal(await inviteSellerToDeal({ ...deps, template: async (_p, data) => { tpl.push(data); } }, input('d6', '+2348050000004')), 'whatsapp');
  assert.deepEqual(tpl[0], { '1': 'Ada', '2': '₦25,000', '3': 'Ankara dress', '4': 'https://testing.cleerpayments.com/a/ABCD-1234' });
  assert.ok(sellerInviteSms('Ada', 'x', 1500, 'https://l').length < 200);
});

// 4. Photo listing
test('a captioned photo becomes a shop item only after YES, through the app’s listing save', async () => {
  assert.deepEqual(parseCaption('Ankara dress 25000 5'), { title: 'Ankara dress', price: 25000, stock: 5 });
  assert.deepEqual(parseCaption('Ankara dress 25k'), { title: 'Ankara dress', price: 25000, stock: null });
  assert.deepEqual(parseCaption('iPhone 12 250000'), { title: 'iPhone 12', price: 250000, stock: null });
  assert.deepEqual(parseCaption('iPhone 12 25000'), { title: 'iPhone 12', price: 25000, stock: null });
  assert.deepEqual(parseCaption('Shoes, ₦4,500, 3 left'), { title: 'Shoes', price: 4500, stock: 3 });
  assert.equal(parseCaption('look at this'), null);
  assert.equal(pictureKind(JPEG), 'image/jpeg');
  assert.equal(pictureKind(Buffer.from('<html>not a picture')), null);

  const published: any[] = [], saved: string[] = [];
  let bytes = JPEG;
  const photo: PhotoDeps = { shop: async () => ({ id: 's1', handle: 'ada-styles', status: 'LIVE' }), fetch: async () => ({ bytes, mime: 'image/jpeg' }),
    save: async (uid, _b, mime) => { saved.push(mime); return `storefronts/eu-west-1:${uid}/wa-1.jpg`; },
    publish: async (uid, p) => { published.push([uid, p]); return { id: 'l1' }; }, limit: async () => true, webBase: 'https://testing.cleerpayments.com', now: () => NOW };
  const c = chat({ photo });
  const preview = await c.send('[image message received. Ask the customer to describe it in text; attachments are not imported.]',
    { photo: { provider: 'termii', url: 'https://media.termii.com/x.jpg', caption: 'Ankara dress 25000 5' } });
  assert.match(preview, /New item for your shop/); assert.match(preview, /₦25,000/); assert.match(preview, /In stock: 5/);
  assert.equal(published.length, 0, 'nothing is published before YES');
  assert.match(await c.send('YES'), /Published: Ankara dress/);
  assert.deepEqual(published[0], ['seller-1', { title: 'Ankara dress', price: 25000, stock: 5, category: 'physical_goods', photos: [{ key: 'storefronts/eu-west-1:seller-1/wa-1.jpg' }], active: true }]);
  assert.doesNotMatch(await c.send('YES'), /Published/, 'a second YES publishes nothing');

  // NO, a refusal from the app's save, and a file that is not a picture.
  await c.send('[image message received.]', { photo: { provider: 'termii', url: 'https://media.termii.com/x.jpg', caption: 'Bag 9000' } });
  assert.match(await c.send('no'), /nothing was added/);
  const refusing = { ...photo, publish: async () => { throw new Error('NEW_SELLER_LIMIT|New sellers can list items up to ₦50,000.'); } };
  const r1 = await photoTurn({ provider: 'termii', url: 'https://media.termii.com/x.jpg', caption: 'Car 9000000' }, 'seller-1', refusing);
  assert.match((await photoConfirm('yes', 'seller-1', r1.session!, refusing))!.text, /New sellers can list items up to ₦50,000. Nothing was added/);
  bytes = Buffer.from('MZ not an image');
  assert.match((await photoTurn({ provider: 'termii', url: 'https://media.termii.com/x.jpg', caption: 'Bag 9000' }, 'seller-1', photo)).text, /isn’t a JPEG/);
  // A photo with no Cleer shop behind it, and a number with no seller tools, gets the usual photo reply.
  assert.match((await photoTurn({ provider: 'termii', url: 'https://x.termii.com/a', caption: 'Bag 9000' }, 'u', { ...photo, shop: async () => null })).text, /SETUP SHOP/);
  assert.match(await chat({}).send('[image message received. x]', { photo: { provider: 'termii', url: 'https://media.termii.com/x.jpg', caption: 'Bag 9000' } }), /can’t open photos/);
});

// 5. ORDER / OFFER / ACCEPT / COUNTER / DECLINE
function offersFixture() {
  const records = new Map<string, any>(), notes: any[] = [], bought: any[] = [], made: any[] = [];
  const listing = { id: 'dress-1', ownerId: 'seller-1', storefrontId: 's1', title: 'Black dress', price: 35000, active: true, stock: 2 };
  const d: OrderDeps = {
    store: { putRecord: async (id, item) => { records.set(id, { ...item, id }); }, record: async id => records.get(id) ?? null,
      moveRecord: async (id, from, patch) => { const r = records.get(id); if (!r || r.status !== from) return false; Object.assign(r, patch); return true; } },
    limit: async () => true, listing: async id => id === listing.id ? listing : null,
    buy: async (uid, p) => { bought.push([uid, p]); return { id: 'deal-9' }; }, deal: async () => ({ id: 'deal-9', shortCode: 'BUYX-0001' }),
    createAsSeller: async (sid, input) => { made.push([sid, input]); return { id: `deal-${made.length}`, shortCode: `OFFR-000${made.length}` }; },
    notify: async (uid, heading, text) => { notes.push({ uid, heading, text }); }, firstName: async () => 'Ada', webBase: 'https://testing.cleerpayments.com', now: () => NOW,
  };
  const scope: WaSession = { step: 'shop_scope', draft: { handle: 'ada-styles', items: ['dress-1'] } };
  return { d, records, notes, bought, made, scope, listing };
}
test('ORDER uses the app’s Buy safely; OFFER reaches the seller, who accepts or counters with YES', async () => {
  const f = offersFixture();
  assert.deepEqual(orderRequest('ORDER 1', f.scope), { kind: 'order', n: 1 });
  assert.equal(orderRequest('ORDER 1', null), null, 'only after SHOP results');
  assert.deepEqual(orderRequest('offer 1 25k', f.scope), { kind: 'offer', n: 1, price: 25000 });
  assert.deepEqual(orderRequest('COUNTER 30000', null), { kind: 'answer', verb: 'counter', ref: undefined, price: 30000 });

  const order = await orderTurn({ kind: 'order', n: 1 }, 'buyer-1', '+2348031111111', 'm1', f.scope, f.d);
  assert.match(order.text, /BUYX-0001/); assert.match(order.text, /action=pay/);
  assert.equal(f.bought[0][1].listingId, 'dress-1'); assert.equal(f.bought[0][1].expectedUnitPrice, 35000);
  assert.match(f.bought[0][1].requestId, /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-a[0-9a-f]{3}-[0-9a-f]{12}$/);
  assert.match((await orderTurn({ kind: 'order', n: 1 }, 'seller-1', '+234', 'm2', f.scope, f.d)).text, /can’t be bought/, 'not your own item');

  assert.match((await orderTurn({ kind: 'offer', n: 1, price: 40000 }, 'buyer-1', '+234', 'm3', f.scope, f.d)).text, /not below the price/);
  assert.match((await orderTurn({ kind: 'offer', n: 1, price: 30000 }, 'buyer-1', '+234', 'm4', f.scope, f.d)).text, /Offer sent: ₦30,000/);
  assert.equal(f.notes[0].uid, 'seller-1'); assert.match(f.notes[0].text, /Ada offered ₦30,000.*ACCEPT, COUNTER <price> or DECLINE/);

  // The seller's ACCEPT asks first; YES makes one deal as the seller at the offered price.
  const ask = await orderTurn({ kind: 'answer', verb: 'accept' }, 'seller-1', '+234', 'm5', null, f.d);
  assert.match(ask.text, /Reply \*YES\*/); assert.equal(f.made.length, 0);
  assert.equal(orderRequest('yes', ask.session)?.kind, 'confirm');
  const yes = await orderTurn({ kind: 'confirm', yes: true }, 'seller-1', '+234', 'm6', ask.session, f.d);
  assert.match(yes.text, /OFFR-0001 made at ₦30,000/);
  assert.deepEqual(f.made[0], ['seller-1', { buyerId: 'buyer-1', item: 'Black dress', amount: 30000 }]);
  assert.match((await orderTurn({ kind: 'confirm', yes: true }, 'seller-1', '+234', 'm7', ask.session, f.d)).text, /no longer open/);
  assert.equal(f.made.length, 1, 'a second YES makes no second deal');
  // Someone else's ACCEPT finds nothing.
  assert.match((await orderTurn({ kind: 'answer', verb: 'accept' }, 'stranger', '+234', 'm8', null, f.d)).text, /no offer waiting/);
});
test('COUNTER needs YES, the buyer then accepts or declines, and DECLINE closes an offer', async () => {
  const f = offersFixture();
  await orderTurn({ kind: 'offer', n: 1, price: 28000 }, 'buyer-1', '+234', 'm1', f.scope, f.d);
  const ask = await orderTurn({ kind: 'answer', verb: 'counter', price: 32000 }, 'seller-1', '+234', 'm2', null, f.d);
  assert.match(ask.text, /counter-offer of ₦32,000/);
  await orderTurn({ kind: 'confirm', yes: true }, 'seller-1', '+234', 'm3', ask.session, f.d);
  assert.match(f.notes.at(-1).text, /seller can do ₦32,000/); assert.equal(f.notes.at(-1).uid, 'buyer-1');
  const took = await orderTurn({ kind: 'answer', verb: 'accept' }, 'buyer-1', '+234', 'm4', null, f.d);
  assert.match(took.text, /made at ₦32,000/);
  assert.deepEqual(f.made[0], ['seller-1', { buyerId: 'buyer-1', item: 'Black dress', amount: 32000 }]);
  // A new offer, declined by the seller.
  await orderTurn({ kind: 'offer', n: 1, price: 20000 }, 'buyer-2', '+234', 'm5', f.scope, f.d);
  assert.match((await orderTurn({ kind: 'answer', verb: 'decline' }, 'seller-1', '+234', 'm6', null, f.d)).text, /declined/);
  assert.match(f.notes.at(-1).text, /declined your ₦20,000 offer/);
});
test('SHOP results remember the numbered items for ORDER and OFFER', async () => {
  const shop = { id: 's1', ownerId: 'seller-1', handle: 'ada-styles', name: 'Ada', status: 'LIVE' };
  const items = [{ id: 'dress-1', ownerId: 'seller-1', storefrontId: 's1', title: 'Black dress', price: 35000, active: true, stock: 2 }];
  const client = { models: { Storefront: { storefrontByHandle: async () => ({ data: [shop] }) }, User: { get: async () => ({ data: { id: 'seller-1', kycTier: 'NIN', accountStatus: 'ACTIVE' } }) },
    Listing: { listingsByStorefront: async () => ({ data: items }) } } };
  const r = await commerceTurn({ kind: 'shop', handle: 'ada-styles', query: '' }, null, { client, base: 'https://testing.cleerpayments.com', orders: true, now: () => NOW });
  // The seller rides on the scope, so the chat shows in their inbox in the app (shop-desk.ts).
  assert.deepEqual(r.session?.draft, { handle: 'ada-styles', sellerId: 'seller-1', items: ['dress-1'] });
  assert.match(r.text, /ORDER 1/);
});

// 6. DAILY
test('DAILY ON/OFF, and the 8pm run sends one summary to opted-in sellers who sold', async () => {
  const set: any[] = [];
  const on = await toolsTurn({ kind: 'daily', on: true }, 'seller-1', null, features({ daily: async (u, v) => { set.push([u, v]); } }), NOW);
  assert.match(on.text, /Daily summary on/); assert.deepEqual(set, [['seller-1', true]]);
  assert.deepEqual(toolsRequest('daily off'), { kind: 'daily', on: false });

  const eight = Date.parse('2026-12-21T19:05:00Z');
  assert.equal(summaryDue(eight), true); assert.equal(summaryDue(Date.parse('2026-12-21T18:55:00Z')), false); assert.equal(summaryDue(Date.parse('2026-12-21T19:35:00Z')), false);
  const { from } = lagosDay(eight);
  assert.equal(from, '2026-12-20T23:00:00.000Z');
  const today = '2026-12-21T12:00:00.000Z';
  const deals: Record<string, any[]> = {
    'seller-1': [{ id: 'a', recipientId: 'seller-1', status: 'FUNDED', amount: 20000, createdAt: today }, { id: 'b', recipientId: 'seller-1', status: 'RELEASED', amount: 5000, createdAt: '2026-12-10T00:00:00Z', updatedAt: today }],
    'seller-2': [{ id: 'c', recipientId: 'seller-2', status: 'FUNDED', amount: 9000, createdAt: '2026-12-01T00:00:00Z' }],
    'seller-3': [{ id: 'd', recipientId: 'seller-3', status: 'FUNDED', amount: 9000, createdAt: today }],
  };
  const client = { models: {
    Agreement: { agreementsBySellerAndDate: async ({ recipientId }: any) => ({ data: deals[recipientId] ?? [] }) },
    Storefront: { storefrontByOwner: async ({ ownerId }: any) => ({ data: [{ id: 's-' + ownerId, ownerId }] }) },
    Listing: { listingsByStorefront: async ({ storefrontId }: any) => ({ data: [{ ownerId: storefrontId.slice(2), active: true, stock: 1, title: 'Black dress' }] }) },
  } };
  const sent: any[] = [], claims = new Set<string>();
  const deps: DailyDeps = { client, optedIn: async () => ['seller-1', 'seller-2', 'seller-3', 'seller-4'], isOn: async u => u !== 'seller-4',
    number: async u => `+23480${u.slice(-1)}0000000`, quiet: async n => n === '+234803' + '0000000', claim: async k => claims.has(k) ? false : (claims.add(k), true),
    send: async (to, data) => { sent.push([to, data]); }, firstName: async () => 'Ada' };
  const run = await runDailySummaries(deps, eight);
  assert.deepEqual(run, { due: true, sent: 1, skipped: 3, failed: 0 }, 'seller-2 sold nothing today, seller-3 said STOP, seller-4 turned it off');
  assert.equal(sent[0][0], '+234801' + '0000000');
  assert.equal(sent[0][1]['2'], 'Your day on Cleer');
  assert.match(sent[0][1]['3'], /1 new order today · ₦20,000 held for you · ₦5,000 paid out today · Low stock: Black dress \(1\)/);
  assert.ok(sent[0][1]['3'].length <= 250);
  assert.equal((await runDailySummaries(deps, eight)).sent, 0, 'once a day');
  assert.equal((await runDailySummaries(deps, NOW)).due, false);
  assert.match(summaryLine({ orders: 2, held: 0, paidOut: 0, low: [], partial: false }), /2 new orders today/);
});

// 7 and 8. AVA OFF / ON and growth posts, through the vendor service's own rules.
class Memory implements Store {
  rows = new Map<string, Row>();
  private k(k: Key) { return k.pk + '|' + k.sk; }
  async get(k: Key) { return structuredClone(this.rows.get(this.k(k))); }
  async list(pk: string, prefix: string, limit: number) { const rows = [...this.rows.values()].filter(r => r.pk === pk && r.sk.startsWith(prefix)); return { rows: structuredClone(rows.slice(0, limit)), partial: rows.length > limit }; }
  async commit(changes: Change[]) {
    if (changes.some(c => this.rows.get(this.k(c.key))?.v !== c.before?.v)) return false;
    for (const c of changes) { if (c.check) continue; if (!c.after) this.rows.delete(this.k(c.key)); else this.rows.set(this.k(c.key), structuredClone({ ...c.after, ...c.key, v: (c.before?.v ?? 0) + 1 })); }
    return true;
  }
}
function vendor() {
  const PHONE = '+2348011111111';
  const data = { models: {
    Storefront: { storefrontByOwner: async () => ({ data: [{ id: 'shop-a', ownerId: 'seller-1', handle: 'bella-shop', status: 'LIVE', name: 'Bella', whatsapp: PHONE }] }) },
    User: { get: async () => ({ data: { id: 'seller-1', kycTier: 'NIN' } }) },
    Listing: { get: async () => ({ data: { id: 'dress-a', ownerId: 'seller-1', storefrontId: 'shop-a', title: 'Blue dress', active: true, stock: 3, price: 20000 } }) },
  } };
  const meta = { verifyNumber: async () => PHONE, verifyTemplate: async () => {}, send: async () => 'wamid.1' };
  const s = new VendorService(new Memory(), data, meta as any, 'https://test.cleer.example', () => NOW, '999');
  const op = (action: string, p: any = {}) => s.operator(action, { reason: 'Authorized test operation', ...p });
  return { s, op, connect: async () => { await s.seller('seller-1', 'requestConnection', { accountId: '101', phoneId: '111', displayPhone: PHONE }); await op('activate', { ownerId: 'seller-1' }); } };
}
test('AVA OFF / AVA ON use the seller’s own pause, and AVA ON never undoes a pause by Cleer', async () => {
  const v = vendor(); await v.connect();
  const as = (uid: string, action: string, p?: any) => v.s.seller(uid, action, p);
  const f = features({ vendor: as });
  assert.deepEqual(toolsRequest('AVA OFF'), { kind: 'ava', on: false }); assert.deepEqual(toolsRequest('resume ava'), { kind: 'ava', on: true });
  assert.match((await toolsTurn({ kind: 'ava', on: false }, 'seller-1', null, f, NOW)).text, /Ava is paused/);
  assert.equal((await v.s.seller('seller-1', 'status') as any).binding.status, 'PAUSED');
  assert.match((await toolsTurn({ kind: 'ava', on: true }, 'seller-1', null, f, NOW)).text, /Ava is back on/);
  assert.equal((await v.s.seller('seller-1', 'status') as any).binding.status, 'ACTIVE');
  await v.op('pause', { ownerId: 'seller-1' });
  assert.match((await toolsTurn({ kind: 'ava', on: true }, 'seller-1', null, f, NOW)).text, /Cleer paused your shop assistant line/);
  assert.equal((await v.s.seller('seller-1', 'status') as any).binding.status, 'PAUSED');
  assert.match((await toolsTurn({ kind: 'ava', on: false }, 'nobody-1', null, f, NOW)).text, /don’t have your own shop assistant line/);
});
test('POSTS lists drafts; APPROVE records the seller’s yes and still waits for Cleer review; SKIP cancels', async () => {
  const v = vendor(); await v.connect();
  const as = (uid: string, action: string, p?: any) => v.s.seller(uid, action, p);
  const f = features({ vendor: as });
  const due = new Date(NOW + 3 * 3_600_000).toISOString();
  const a = await v.s.seller('seller-1', 'draft', { kind: 'OFFER', listingId: 'dress-a', dueAt: due }) as any;
  const b = await v.s.seller('seller-1', 'draft', { kind: 'OFFER', listingId: 'dress-a', dueAt: new Date(NOW + 4 * 3_600_000).toISOString() }) as any;
  const list = await toolsTurn({ kind: 'posts' }, 'seller-1', null, f, NOW);
  assert.match(list.text, /\*1\.\*.*Blue dress/s); assert.deepEqual(list.session?.draft?.posts, [a.id, b.id]);
  assert.deepEqual(toolsRequest('approve 1'), { kind: 'post', approve: true, n: 1 });
  assert.match((await toolsTurn({ kind: 'post', approve: true, n: 1 }, 'seller-1', list.session, f, NOW)).text, /waiting on Cleer review/);
  const status = (await v.s.seller('seller-1', 'status') as any).campaigns;
  const first = status.find((c: any) => c.id === a.id);
  assert.equal(first.status, 'DRAFT', 'the seller’s yes never queues a send'); assert.ok(first.sellerApprovedAt);
  // Cleer's own review is unchanged: it still needs consenting recipients before anything is queued.
  await assert.rejects(v.op('approve', { ownerId: 'seller-1', id: a.id }), /NO_CONSENTED_RECIPIENTS/);
  assert.match((await toolsTurn({ kind: 'post', approve: false, n: 2 }, 'seller-1', list.session, f, NOW)).text, /Skipped post 2/);
  assert.equal((await v.s.seller('seller-1', 'status') as any).campaigns.find((c: any) => c.id === b.id).status, 'CANCELLED');
  assert.match((await toolsTurn({ kind: 'post', approve: true, n: 1 }, 'seller-1', null, f, NOW)).text, /Send \*POSTS\* first/);
});
