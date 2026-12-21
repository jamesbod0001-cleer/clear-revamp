import test from 'node:test';
import assert from 'node:assert/strict';
import { handleFor, parseItem, shopStep, type ShopDeps } from './shop-flow';
import { commerceRequest, commerceTurn, type CommerceDeps } from './commerce-assistant';
import { WhatsAppAssistant, type AssistantDeps } from './assistant';
import type { WaSession } from './store';

const NOW = Date.parse('2026-12-21T10:00:00Z');
const WEB = 'https://testing.cleerpayments.com';

test('a product in one message: name, price and how many', () => {
  assert.deepEqual(parseItem('White sneakers 25000 x3'), { title: 'White sneakers', price: 25000, stock: 3 });
  assert.deepEqual(parseItem('Canvas bag ₦17k 5 pcs'), { title: 'Canvas bag', price: 17000, stock: 5 });
  assert.deepEqual(parseItem('Human hair wig 45,000'), { title: 'Human hair wig', price: 45000, stock: null });
  assert.deepEqual(parseItem('iPhone 13 Pro 450k x1'), { title: 'iPhone 13 Pro', price: 450000, stock: 1 });
  for (const t of ['hello', '25000 x3', 'White sneakers', 'menu']) assert.equal(parseItem(t), null, t);
  assert.equal(handleFor('Tunde’s Kicks'), 'tundes-kicks');
  assert.equal(handleFor('Tunde’s Kicks', 1), 'tundes-kicks-2');
  assert.equal(handleFor('AB'), 'ab-shop');
  assert.equal(handleFor('Support'), 'support-shop');
});

function shopDeps(opts: { eligible?: boolean; taken?: number } = {}) {
  const calls: string[] = [];
  let shop: { handle: string; name: string; status: string } | null = null;
  let taken = opts.taken ?? 0;
  const d: ShopDeps = {
    mine: async () => shop,
    create: async (_u, name, handle) => {
      calls.push(`create:${handle}`);
      if (taken-- > 0) throw new Error('HANDLE_TAKEN|HANDLE_TAKEN');
      shop = { handle, name, status: 'DRAFT' };
    },
    addItem: async (_u, i) => { calls.push(`item:${i.title}:${i.price}:${i.stock}`); },
    open: async () => {
      calls.push('open');
      if (opts.eligible === false) throw new Error('NOT_ELIGIBLE|Verify your NIN · Add a payout bank account');
      shop!.status = 'LIVE';
    },
    links: (h, n) => ({ page: `${WEB}/s/${h}`, chat: `https://wa.me/2348140779765?text=${encodeURIComponent(`Hi ${n} · shop ${h}`)}` }),
  };
  return { d, calls };
}

test('open a shop in the chat: name, products, open; every step through the app’s own shop rules', async () => {
  const { d, calls } = shopDeps({ taken: 1 });
  let r = await shopStep('o_name', {}, 'Tunde’s Kicks', undefined, 'seller', d);
  assert.deepEqual(calls, ['create:tundes-kicks', 'create:tundes-kicks-2']);
  assert.match(r.replies[0].text, /Example: \*White sneakers 25000 x3\*/);
  r = await shopStep('o_item', r.next!.draft, 'White sneakers 25000 x3', undefined, 'seller', d);
  assert.match(r.replies[0].text, /^\*Added:\* White sneakers · ₦25,000 · 3 in stock/);
  assert.deepEqual(r.replies[0].interactive?.kind === 'buttons' && r.replies[0].interactive.options.map(o => o.id), ['wa_o_open', 'wa_o_more']);
  assert.equal(r.next?.step, 'o_more');
  // A second product typed straight away is added too.
  r = await shopStep('o_more', r.next!.draft, 'Canvas low-tops 18000 x5', undefined, 'seller', d);
  assert.equal(calls.at(-1), 'item:Canvas low-tops:18000:5');
  r = await shopStep('o_more', r.next!.draft, '', 'wa_o_open', 'seller', d);
  assert.equal(calls.at(-1), 'open');
  assert.match(r.replies[0].text, /Your shop: https:\/\/testing\.cleerpayments\.com\/s\/tundes-kicks-2/);
  assert.match(r.replies[1].text, /Pay safely/);
  assert.equal(r.next, null);
});

test('a shop that can’t open yet says why, with the chat’s own way to fix it, and keeps what was saved', async () => {
  const { d } = shopDeps({ eligible: false });
  const r1 = await shopStep('o_name', {}, 'Ada Wigs', undefined, 'seller', d);
  const r2 = await shopStep('o_more', r1.next!.draft, 'open', undefined, 'seller', d);
  assert.match(r2.replies[0].text, /^\*Before your shop can open:\*\n• Verify your NIN\n• Add a payout bank account\nSend \*ID\* to confirm who you are\.\nSend \*BANK\*/);
  assert.match(r2.replies[0].text, /Your shop and products are saved/);
  assert.match((await shopStep('o_item', {}, 'Wig 50', undefined, 'seller', d)).replies[0].text, /at least ₦100/);
  assert.match((await shopStep('o_name', {}, 'Call 08031234567', undefined, 'seller', d)).replies[0].text, /no phone number or link/);
});

// The chat, end to end: a seller opens a shop; a buyer greets the shop, picks an item and gets the bank account.
const store = { id: 'store-1', ownerId: 'seller', handle: 'tundes-kicks', name: 'Tunde’s Kicks', status: 'LIVE' };
const sneakers = { id: 'l1', ownerId: 'seller', storefrontId: 'store-1', title: 'White sneakers', price: 25000, stock: 3, active: true };
function chat(userId: string, invites = false) {
  let session: WaSession | null = null;
  const sent: any[] = [], buys: string[] = [];
  const client = { models: {
    Storefront: { storefrontByHandle: async ({ handle }: any) => ({ data: handle === store.handle ? [store] : [] }), storefrontByOwner: async ({ ownerId }: any) => ({ data: ownerId === 'seller' ? [store] : [] }) },
    User: { get: async ({ id }: any) => ({ data: { id, kycTier: 'NIN', accountStatus: 'ACTIVE', completedCount: 9 } }) },
    Listing: { listingsByStorefront: async () => ({ data: [sneakers] }) } } };
  const cd: CommerceDeps = { client, base: WEB, now: () => NOW, inviteSeller: invites };
  const deal = { id: 'deal-9', shortCode: '8M4T-ABCD', senderId: 'buyer', recipientId: 'seller', status: 'AWAITING_FUNDING', amount: 25000,
    description: 'White sneakers', disbursementType: 'ONE_TIME', category: 'physical_goods', storefrontListingId: 'l1' };
  const d: AssistantDeps = {
    store: { claim: async () => true, link: async () => ({ userId, linkedAt: '' }), linkNumber: async () => '', newLinkToken: async () => '', unlinkNumber: async () => {},
      session: async () => session, saveSession: async (_n, s) => { session = s; }, clearSession: async () => { session = null; } },
    threads: { thread: async () => ({ status: 'AI' }), reply: async (r: any) => { sent.push(r); }, setAssistantState: async () => {} },
    deals: async () => [], deal: async () => null, act: async () => { throw Error('no'); }, limit: async () => true, webBase: WEB,
    commerce: (r, u) => commerceTurn(r, u, cd),
    ...(invites ? { inviteCode: async (u: string) => u === 'seller' ? 'TUNDE8K2' : 'X' } : {}),
    shopFlow: { ...shopDeps().d, mine: async (u: string) => u === 'seller' ? { handle: store.handle, name: store.name, status: 'LIVE' } : null },
    shopBuy: { item: async id => id === 'l1' ? { id: 'l1', title: 'White sneakers', price: 25000, stock: 3, shop: 'Tunde’s Kicks' } : null,
      buy: async (u, id, price) => { buys.push(`${u}:${id}:${price}`); return 'deal-9'; } },
    pay: { join: async () => { throw Error('a shop order is the buyer’s own: nothing to join'); }, deal: async () => deal, total: () => 25838,
      customer: async () => 'cus_1', account: async () => ({ accountNumber: '9912345678', bankName: 'Wema Bank', amount: 25838 }) },
  } as AssistantDeps;
  let i = 0;
  const send = (text: string, choiceId?: string) => new WhatsAppAssistant(d).handle({ messageId: String(++i), threadId: 't', number: '+2348021234567', name: 'T', text, choiceId });
  return { send, sent, buys, session: () => session };
}

test('a buyer greets a shop, picks an item, and gets the bank account to pay into, in the chat', async () => {
  const c = chat('buyer');
  await c.send('Hi Tunde’s Kicks · shop tundes-kicks');
  const intro = c.sent.at(-2).text;
  assert.match(intro, /^Hi, I’m Ava, Cleer’s automated assistant for \*Tunde’s Kicks\*/);
  assert.match(intro, /• White sneakers — ₦25,000 \(3 left\)/);
  const list = c.sent.at(-1).interactive;
  assert.equal(list.kind, 'list');
  assert.equal(list.sections[0].options[0].id, 'wa_buy:l1');
  await c.send('', 'wa_buy:l1');
  assert.match(c.sent.at(-1).text, /\*White sneakers\* from \*Tunde’s Kicks\*\n₦25,000 · 3 left/);
  assert.equal(c.sent.at(-1).interactive.options[0].id, 'wa_buyok:l1:25000');
  await c.send('', 'wa_buyok:l1:25000');
  assert.deepEqual(c.buys, ['buyer:l1:25000']);
  const said = c.sent.slice(-3).map(x => x.text);
  assert.match(said[0], /^\*Agreed\. Pay ₦25,838 by bank transfer\*/);
  assert.equal(said[1], '9912345678');
});

test('SHOP shows the menu; a post is drafted, another wording asked for, then approved as a message to forward', async () => {
  const c = chat('seller');
  await c.send('SHOP');
  const menu = c.sent.at(-1).interactive;
  assert.deepEqual(menu.sections[0].options.map((o: any) => o.id), ['wa_o_add', 'wa_sh_change', 'wa_sh_share', 'wa_sh_low', 'wa_sh_report', 'wa_sh_post']);
  await c.send('', 'wa_sh_share');
  assert.match(c.sent.at(-3).text, /Buyers chat with Cleer about it here: https:\/\/wa\.me\/2348140779765/);
  await c.send('POST white sneakers');
  assert.match(c.sent.at(-1).text, /^\*Your post · draft\*\n“White sneakers, ₦25,000\. Pay safely through Cleer/);
  await c.send('', 'wa_pr_alt');
  assert.match(c.sent.at(-1).text, /“Now available: White sneakers, ₦25,000\./);
  await c.send('', 'wa_pr_ok');
  assert.match(c.sent.at(-2).text, /^\*Approved\.\* Forward the next message to \*My status\*/);
  assert.match(c.sent.at(-1).text, /^Now available: White sneakers, ₦25,000\. Your payment is held safely until delivery\. Order: https/);
  // A seller never gets their own items to buy.
  await c.send('Hi Tunde’s Kicks · shop tundes-kicks');
  assert.equal(c.sent.at(-1).interactive, undefined);
});

test('PAUSE AVA: buyers of that shop are sent to the seller; RESUME turns her back on; "add 10" adds to the number left', async () => {
  const paused = new Set<string>();
  const shop = { id: 'store-1', ownerId: 'seller', handle: 'tundes-kicks', name: 'Tunde’s Kicks', status: 'LIVE', whatsapp: '+2348031234567' };
  const writes: any[] = [];
  const client = { models: {
    Storefront: { storefrontByHandle: async () => ({ data: [shop] }), storefrontByOwner: async ({ ownerId }: any) => ({ data: ownerId === 'seller' ? [shop] : [] }) },
    User: { get: async ({ id }: any) => ({ data: { id, kycTier: 'NIN', accountStatus: 'ACTIVE', completedCount: 9 } }) },
    Listing: { listingsByStorefront: async () => ({ data: [{ ...sneakers, title: 'Canvas low-tops', stock: 5 }] }), get: async () => ({ data: { ...sneakers, title: 'Canvas low-tops', stock: 5 } }) } },
    graphql: async ({ variables }: any) => { writes.push(variables); return { data: { updateListing: { id: 'l1' } } }; } };
  const d: CommerceDeps = { client, base: WEB, now: () => NOW, paused: async id => paused.has(id), setPaused: async (id, on) => { on ? paused.add(id) : paused.delete(id); } };
  const run = (text: string, uid: string, s: WaSession | null = null) => commerceTurn(commerceRequest(text, s)!, uid, d);
  const menu = await run('SHOP', 'seller');
  assert.equal((menu.interactive as any).sections[0].options.at(-1).id, 'wa_sh_pause');
  assert.match((await run('PAUSE AVA', 'seller')).text, /^\*Ava is paused for Tunde’s Kicks\.\*\nBuyers who message Cleer about your shop are told you’ll reply yourself, with your WhatsApp number/);
  const buyer = await run('Hi Tunde’s Kicks · shop tundes-kicks', 'buyer');
  assert.match(buyer.text, /^\*Tunde’s Kicks\* is answering buyers themselves right now\.\nMessage them on WhatsApp: https:\/\/wa\.me\/2348031234567/);
  assert.equal(buyer.items, undefined);
  assert.equal(((await run('SHOP', 'seller')).interactive as any).sections[0].options.at(-1).id, 'wa_sh_resume');
  assert.equal((await run('RESUME', 'seller')).text, '*Ava is back on.* She answers buyers about your shop again.');
  assert.match((await run('Hi Tunde’s Kicks · shop tundes-kicks', 'buyer')).text, /^Hi, I’m Ava/);
  const ask = await run('add 10 canvas', 'seller');
  assert.match(ask.text, /In stock: 5 left → \*15 left\*/);
  assert.match((await run('YES', 'seller', ask.session)).text, /^\*Done\.\* Canvas low-tops: 15 left\./);
  assert.deepEqual(writes[0].input, { id: 'l1', stock: 15 });
});

test('the greeting only opens a shop when it names one; ordinary greetings are not shop requests', () => {
  assert.deepEqual(commerceRequest('Hi Tunde’s Kicks · shop tundes-kicks', null), { kind: 'shop', handle: 'tundes-kicks', query: '', greet: true });
  assert.equal(commerceRequest('Hi', null), null);
  assert.equal(commerceRequest('Hi, I want to shop', null), null);
});

test('Invite a seller: in the shop menu when turned on; gives the person’s own link and the reward from the rules', async () => {
  const on = chat('seller', true);
  await on.send('SHOP');
  const ids = on.sent.at(-1).interactive.sections[0].options.map((o: any) => o.id);
  assert.equal(ids.at(-1), 'wa_sh_invite');
  await on.send('', 'wa_sh_invite');
  const [why, forward] = on.sent.slice(-2).map((x: any) => x.text);
  assert.match(why, /^\*Invite a seller\*\nWhen a seller joins with your link and finishes their first sale of ₦10,000 or more, you get ₦1,000 and they get ₦500\./);
  assert.match(forward, /Selling is free, I’m paid the moment my buyer gives me the code, and no more fake alerts\./);
  assert.match(forward, /\/r\/TUNDE8K2$/);
});
