import test from 'node:test';
import assert from 'node:assert/strict';
import { answerOffer, dealsKey, lagosDay, offersKey, orderTurn, type OrderDeps } from './shop-orders';
import { chatKey, maskedBuyer, noteShopChat, sellerDesk, takeKey, takenBy, type DeskDeps } from './shop-desk';
import { WhatsAppAssistant, type AssistantDeps } from './assistant';
import type { WaSession } from './store';

const NOW = Date.parse('2026-12-21T10:00:00Z');
const DAY = lagosDay(NOW);
const THREAD = `wa_${'a'.repeat(64)}`;

/** The chat store as WaStore keeps it: records, conditional create and move, and the seller's day lists. */
function memoryStore() {
  const records = new Map<string, any>();
  return {
    records,
    putRecord: async (id: string, item: Record<string, unknown>) => { records.set(id, { ...item, id }); },
    putNew: async (id: string, item: Record<string, unknown>) => { if (records.has(id)) return false; records.set(id, { ...item, id }); return true; },
    record: async (id: string) => records.get(id) ?? null,
    moveRecord: async (id: string, from: string, patch: Record<string, unknown>) => { const r = records.get(id); if (!r || r.status !== from) return false; Object.assign(r, patch); return true; },
    addToSet: async (id: string, value: string) => { const r = records.get(id) ?? { id, ids: new Set<string>() }; r.ids.add(value); records.set(id, r); },
    setMembers: async (id: string) => [...(records.get(id)?.ids ?? [])] as string[],
    deleteRecord: async (id: string) => { records.delete(id); },
  };
}

function shop(floor: number | null | undefined, opts: { failDeal?: boolean } = {}) {
  const store = memoryStore(), notes: any[] = [], made: any[] = [];
  let limits = 0;
  const listing = { id: 'shoe-1', ownerId: 'seller-1', storefrontId: 's1', title: 'Classic white sneakers', price: 35000, active: true, stock: 3 };
  const d: OrderDeps = {
    store, limit: async () => { limits++; return true; }, listing: async id => id === listing.id ? listing : null,
    buy: async () => ({ id: 'deal-buy' }), deal: async () => ({ id: 'deal-buy', shortCode: 'BUYX-0001' }),
    createAsSeller: async (sid, input) => {
      if (opts.failDeal) throw new Error('SELLER_NO_PAYOUT|Add your bank account first: send BANK, then answer the offer again.');
      made.push([sid, input]); return { id: `deal-${made.length}`, shortCode: `OFFR-000${made.length}` };
    },
    notify: async (uid, heading, text) => { notes.push({ uid, heading, text }); }, firstName: async () => 'Tunde',
    webBase: 'https://testing.cleerpayments.com', now: () => NOW,
    ...(floor === undefined ? {} : { floor: async () => floor }),
  };
  const scope: WaSession = { step: 'shop_scope', draft: { handle: 'amakas-kicks', sellerId: 'seller-1', items: ['shoe-1'] } };
  const offer = (price: number, buyer = 'buyer-1', msg = `m${price}`) => orderTurn({ kind: 'offer', n: 1, price }, buyer, '+2348031111111', msg, scope, d);
  return { d, store, notes, made, offer, limits: () => limits };
}

test('Ava agrees an offer at the seller’s lowest price, with the very deal the seller’s ACCEPT makes', async () => {
  const auto = shop(30000);
  const r = await auto.offer(30000);
  assert.match(r.text, /agreed ₦30,000/); assert.match(r.text, /OFFR-0001/); assert.equal(r.dealId, 'deal-1');
  assert.deepEqual(auto.made, [['seller-1', { buyerId: 'buyer-1', item: 'Classic white sneakers', amount: 30000 }]]);
  assert.equal(auto.notes.length, 1); assert.equal(auto.notes[0].uid, 'seller-1');
  assert.match(auto.notes[0].text, /your price ₦35,000, your lowest ₦30,000/);
  // The offer remembers its deal; the deal is on the seller's WhatsApp orders; nothing waits in their Approvals.
  const o = [...auto.store.records.values()].find(x => String(x.id).startsWith('WAOFFER#'));
  assert.equal(o.status, 'ACCEPTED'); assert.equal(o.dealId, 'deal-1'); assert.equal(o.auto, true);
  assert.deepEqual(await auto.store.setMembers(dealsKey('seller-1', DAY)), ['deal-1']);
  assert.deepEqual(await auto.store.setMembers(offersKey('seller-1', DAY)), []);

  // The seller accepting the same offer by hand makes the same deal.
  const manual = shop(null);
  await manual.offer(30000);
  const ref = [...manual.store.records.values()].find(x => String(x.id).startsWith('WAOFFER#')).ref;
  const yes = await answerOffer('seller-1', ref, 'accept', null, manual.d);
  assert.equal(yes.ok, true); assert.equal(yes.dealId, 'deal-1');
  assert.deepEqual(manual.made, auto.made);
});

test('above the lowest price is agreed too; below it, or with no lowest price, the offer goes to the seller', async () => {
  const above = shop(30000);
  assert.match((await above.offer(32000)).text, /agreed ₦32,000/);
  assert.equal(above.made[0][1].amount, 32000);

  for (const f of [shop(30000), shop(null), shop(undefined)]) {
    const r = await f.offer(29000);
    assert.match(r.text, /Offer sent: ₦29,000/); assert.equal(r.dealId, undefined);
    assert.equal(f.made.length, 0, 'no deal without the seller');
    assert.match(f.notes[0].text, /Tunde offered ₦29,000.*ACCEPT, COUNTER <price> or DECLINE/);
    assert.equal((await f.store.setMembers(offersKey('seller-1', DAY))).length, 1, 'waiting in the seller’s Approvals');
  }
});

test('the same offer sent again never makes a second deal', async () => {
  const f = shop(30000);
  const first = await f.offer(31000, 'buyer-1', 'm1');
  const again = await f.offer(31000, 'buyer-1', 'm2');
  assert.equal(f.made.length, 1);
  assert.match(again.text, /already agreed/); assert.match(again.text, /OFFR-0001/); assert.equal(again.dealId, first.dealId);
  assert.equal(f.notes.length, 1, 'the seller is told once');
  assert.equal(f.limits(), 2, 'a repeat doesn’t use up the day’s offers');
  // Another buyer, or another price, is another offer.
  await f.offer(31000, 'buyer-2', 'm3'); await f.offer(33000, 'buyer-1', 'm4');
  assert.equal(f.made.length, 3);
});

test('when Ava can’t make the deal (no bank account yet), the offer goes to the seller instead', async () => {
  const f = shop(30000, { failDeal: true });
  const r = await f.offer(31000);
  assert.match(r.text, /Offer sent: ₦31,000/);
  assert.match(f.notes[0].text, /ACCEPT, COUNTER <price> or DECLINE/);
  const offers: any = await sellerDesk('offers', 'seller-1', {}, desk(f).d);
  assert.equal(offers.offers.length, 1); assert.equal(offers.offers[0].price, 31000);
});

test('with bargaining off in Ava’s settings, Ava agrees nothing herself: the offer goes to the seller', async () => {
  const f = shop(30000);
  const asked: string[] = [];
  f.d.bargain = async id => { asked.push(id); return false; };
  assert.match((await f.offer(31000)).text, /Offer sent: ₦31,000/);
  assert.equal(f.made.length, 0); assert.deepEqual(asked, ['s1']);
  const on = shop(30000);
  on.d.bargain = async () => true;
  assert.match((await on.offer(31000)).text, /agreed ₦31,000/);
  const broken = shop(30000);
  broken.d.bargain = async () => { throw new Error('read failed'); };
  assert.match((await broken.offer(31000)).text, /Offer sent/, 'a settings read that fails never agrees');
});

test('the biggest discount also limits Ava: the stricter of it and the lowest price wins', async () => {
  // ₦35,000 item, lowest ₦25,000, biggest discount 10%: Ava agrees from ₦31,500, not from ₦25,000.
  const f = shop(25000);
  f.d.maxDiscount = async () => 10;
  assert.match((await f.offer(30000)).text, /Offer sent: ₦30,000/, 'within the lowest price but past the 10% discount: the seller decides');
  assert.equal(f.made.length, 0);
  assert.match((await f.offer(31500)).text, /agreed ₦31,500/);
  // A lowest price stricter than the discount still rules.
  const g = shop(34000);
  g.d.maxDiscount = async () => 15;
  assert.match((await g.offer(33000)).text, /Offer sent/);
  // A settings read that fails falls back to the lowest price alone, never looser.
  const h = shop(30000);
  h.d.maxDiscount = async () => { throw new Error('read failed'); };
  assert.match((await h.offer(30000)).text, /agreed ₦30,000/);
});

test('avaLowest: no lowest price means Ava agrees nothing; 0% means only the full price', async () => {
  const { avaLowest } = await import('./listing-floor');
  assert.equal(avaLowest(null, 35000, 10), null);
  assert.equal(avaLowest(25000, 35000, 10), 31500);
  assert.equal(avaLowest(25000, 35000, 0), 35000);
  assert.equal(avaLowest(34000, 35000, 15), 34000);
  assert.equal(avaLowest(25000, 35000, null), 25000);
  assert.equal(avaLowest(25000, 33333, 10), 30000, 'rounded up to the naira, never below the discount');
});

function desk(f = shop(null)) {
  const sent: any[] = [];
  let windowOpen = true;
  const deals: Record<string, any> = {
    'deal-1': { id: 'deal-1', shortCode: 'OFFR-0001', recipientId: 'seller-1', senderId: 'buyer-1', status: 'FUNDED', amount: 30000, description: 'Classic white sneakers', activeShipmentId: 'ship-1', createdAt: '2026-12-21T09:00:00Z' },
    'deal-2': { id: 'deal-2', shortCode: 'OFFR-0002', recipientId: 'seller-1', senderId: 'buyer-2', status: 'AWAITING_FUNDING', amount: 20000, description: 'Bag', createdAt: '2026-12-21T09:30:00Z' },
    'deal-3': { id: 'deal-3', shortCode: 'OTHR-0003', recipientId: 'seller-2', senderId: 'buyer-1', status: 'FUNDED', amount: 9000, description: 'Not yours', createdAt: '2026-12-21T09:40:00Z' },
  };
  const d: DeskDeps = {
    store: f.store, orders: f.d, limit: async () => true, now: () => NOW,
    reply: async input => { if (!windowOpen) throw new Error('The WhatsApp reply window has closed. Wait for a new customer message.'); sent.push(input); return {}; },
    shop: async id => id === 'seller-1' ? { name: 'Amaka’s Kicks', handle: 'amakas-kicks' } : id === 'seller-2' ? { name: 'Other', handle: 'other' } : null,
    buyerLabel: async id => ({ 'buyer-1': maskedBuyer('Tunde', 'Adebayo'), 'buyer-2': maskedBuyer('Ngozi', 'Okafor') } as Record<string, string>)[id] ?? 'A buyer',
    deal: async id => deals[id] ?? null,
    shipment: async id => id === 'ship-1' ? { id, agreementId: 'deal-1', sellerId: 'seller-1', status: 'BOOKED' } : null,
  };
  return { d, sent, closeWindow: () => { windowOpen = false; } };
}

test('Approvals lists only the seller’s own open offers; Accept, Counter and Decline answer them as in the chat', async () => {
  const f = shop(25000), x = desk(f);
  await f.offer(22000, 'buyer-1', 'a'); await f.offer(21000, 'buyer-2', 'b');
  const list: any = await sellerDesk('offers', 'seller-1', {}, x.d);
  assert.equal(list.offers.length, 2);
  assert.deepEqual(Object.keys(list.offers[0]).sort(), ['at', 'buyer', 'expiresAt', 'floor', 'listPrice', 'price', 'ref', 'title']);
  assert.deepEqual(list.offers.map((o: any) => o.buyer).sort(), ['Ngozi O.', 'Tunde A.']);
  assert.equal(list.offers[0].floor, 25000); assert.equal(list.offers[0].listPrice, 35000);
  assert.deepEqual(await sellerDesk('offers', 'seller-2', {}, x.d), { offers: [] }, 'another seller sees none');

  const tunde = list.offers.find((o: any) => o.buyer === 'Tunde A.'), ngozi = list.offers.find((o: any) => o.buyer === 'Ngozi O.');
  assert.equal((await sellerDesk('answerOffer', 'seller-2', { ref: tunde.ref, verb: 'accept' }, x.d) as any).ok, false, 'not your offer');
  assert.equal((await sellerDesk('answerOffer', 'seller-1', { ref: tunde.ref, verb: 'counter', price: 20000 }, x.d) as any).code, 'BAD_PRICE');
  const c: any = await sellerDesk('answerOffer', 'seller-1', { ref: tunde.ref, verb: 'counter', price: 25000 }, x.d);
  assert.equal(c.code, 'COUNTERED'); assert.match(f.notes.at(-1).text, /seller can do ₦25,000/); assert.equal(f.notes.at(-1).uid, 'buyer-1');
  const no: any = await sellerDesk('answerOffer', 'seller-1', { ref: ngozi.ref, verb: 'decline' }, x.d);
  assert.equal(no.code, 'DECLINED'); assert.match(f.notes.at(-1).text, /declined your ₦21,000 offer/);
  assert.deepEqual(await sellerDesk('offers', 'seller-1', {}, x.d), { offers: [] }, 'answered offers leave the list');
  assert.equal(f.made.length, 0);
});

test('Inbox: the seller sees their buyer chats, takes one over, replies, and hands it back', async () => {
  const x = desk();
  await noteShopChat(x.d.store, 'seller-1', THREAD, 'Tunde A.', [{ who: 'buyer', text: 'I need size 43 sneakers', at: '2026-12-21T09:58:00Z' }, { who: 'ava', text: 'Here are 3 that fit.', at: '2026-12-21T09:58:00Z' }], NOW);
  const list: any = await sellerDesk('chats', 'seller-1', {}, x.d);
  assert.deepEqual(list.chats, [{ threadId: THREAD, buyer: 'Tunde A.', last: 'Here are 3 that fit.', lastWho: 'ava', at: '2026-12-21T10:00:00.000Z', mine: false }]);
  assert.deepEqual(await sellerDesk('chats', 'seller-2', {}, x.d), { chats: [] });
  await assert.rejects(sellerDesk('chat', 'seller-2', { threadId: THREAD }, x.d), /NOT_FOUND/, 'not their chat');

  await assert.rejects(sellerDesk('send', 'seller-1', { threadId: THREAD, text: 'Hi', requestId: 'req-00001' }, x.d), /NOT_TAKEN/);
  assert.deepEqual(await sellerDesk('takeOver', 'seller-1', { threadId: THREAD }, x.d), { ok: true, mine: true });
  assert.deepEqual(await takenBy(x.d.store, THREAD), { sellerId: 'seller-1', handle: 'amakas-kicks' });
  await assert.rejects(sellerDesk('takeOver', 'seller-2', { threadId: THREAD }, x.d), /NOT_FOUND/);

  // The buyer is told the shop is answering, what never to send, and how to leave.
  assert.equal(x.sent.length, 1);
  assert.match(x.sent[0].text, /^\*Amaka’s Kicks is answering you here\.\*/);
  await sellerDesk('send', 'seller-1', { threadId: THREAD, text: 'Yes, I have 43 in white.', requestId: 'req-00001' }, x.d);
  assert.equal(x.sent.length, 2);
  assert.equal(x.sent[1].threadId, THREAD); assert.equal(x.sent[1].text, '*Amaka’s Kicks:* Yes, I have 43 in white.');
  assert.equal(x.sent[1].actor, 'system:shop-seller:seller-1'); assert.match(x.sent[1].requestId, /^[a-f0-9]{32}$/);
  const chat: any = await sellerDesk('chat', 'seller-1', { threadId: THREAD }, x.d);
  assert.equal(chat.mine, true); assert.deepEqual(chat.messages.at(-1), { who: 'seller', text: 'Yes, I have 43 in white.', at: '2026-12-21T10:00:00.000Z' });

  x.closeWindow();
  await assert.rejects(sellerDesk('send', 'seller-1', { threadId: THREAD, text: 'Still there?', requestId: 'req-00002' }, x.d), /WINDOW_CLOSED/);
  assert.deepEqual(await sellerDesk('handBack', 'seller-1', { threadId: THREAD }, x.d), { ok: true, mine: false });
  assert.equal(await takenBy(x.d.store, THREAD), null);
});

test('Orders: only this seller’s paid WhatsApp deals, the buyer by first name and initial, with the delivery state', async () => {
  const x = desk();
  for (const id of ['deal-1', 'deal-2', 'deal-3']) await x.d.store.addToSet(dealsKey('seller-1', DAY), id, 60);
  const r: any = await sellerDesk('orders', 'seller-1', {}, x.d);
  assert.deepEqual(r.orders, [{ id: 'deal-1', shortCode: 'OFFR-0001', item: 'Classic white sneakers', amount: 30000, status: 'FUNDED', buyer: 'Tunde A.', delivery: 'BOOKED', at: '2026-12-21T09:00:00Z' }]);
  await assert.rejects(sellerDesk('nope', 'seller-1', {}, x.d), /UNKNOWN_ACTION/);
});

test('names are masked: first name and an initial, never a number', () => {
  assert.equal(maskedBuyer('tunde adebayo'), 'Tunde A.');
  assert.equal(maskedBuyer('Ngozi'), 'Ngozi');
  assert.equal(maskedBuyer('+2348031111111'), 'WhatsApp buyer');
  assert.equal(maskedBuyer('', null), 'WhatsApp buyer');
});

/** A buyer (no Cleer account) chatting about a shop, with the seller's inbox kept in memory. */
function buyerChat() {
  let session: WaSession | null = null; const sent: any[] = []; let i = 0;
  const store = memoryStore();
  const d: AssistantDeps = {
    store: { claim: async () => true, link: async () => null, linkNumber: async () => '', newLinkToken: async () => 'tok'.padEnd(22, 'x'),
      unlinkNumber: async () => {}, session: async () => session, saveSession: async (_n, s) => { session = s; }, clearSession: async () => { session = null; } },
    threads: { thread: async () => ({ status: 'AI' }), reply: async r => { sent.push(r); }, setAssistantState: async () => {} },
    deals: async () => [], deal: async () => null, act: async () => { throw Error('no writes'); }, limit: async () => true,
    webBase: 'https://testing.cleerpayments.com', now: () => NOW,
    commerce: async () => ({ text: 'Amaka’s Kicks · 3 sneakers in size 43', session: { step: 'shop_scope', draft: { handle: 'amakas-kicks', sellerId: 'seller-1' } } }),
    shopChats: { taken: id => takenBy(store, id), note: (s, t, b, l) => noteShopChat(store, s, t, b, l, NOW) },
  };
  const send = async (text: string) => {
    const before = sent.length;
    await new WhatsAppAssistant(d).handle({ messageId: `m${++i}`, threadId: THREAD, number: '+2348031111111', name: 'Tunde Adebayo', text });
    return sent.slice(before).map(r => r.text as string);
  };
  return { send, store };
}

test('Ava keeps the seller’s inbox, and stays quiet in a chat the seller took over until it is handed back', async () => {
  const c = buyerChat();
  assert.equal((await c.send('shop amakas-kicks')).length, 1);
  const kept = await c.store.record(chatKey('seller-1', THREAD));
  assert.equal(kept.buyer, 'Tunde A.');
  assert.deepEqual(kept.messages.map((m: any) => [m.who, m.text]), [['buyer', 'shop amakas-kicks'], ['ava', 'Amaka’s Kicks · 3 sneakers in size 43']]);

  await c.store.putRecord(takeKey(THREAD), { sellerId: 'seller-1', handle: 'amakas-kicks' });
  assert.deepEqual(await c.send('Do you have it in black?'), [], 'Ava says nothing');
  assert.deepEqual((await c.store.record(chatKey('seller-1', THREAD))).messages.at(-1), { who: 'buyer', text: 'Do you have it in black?', at: '2026-12-21T10:00:00.000Z' });
  assert.equal((await c.send('AGENT')).length, 1, 'asking for Cleer still works');

  await c.store.deleteRecord(takeKey(THREAD));
  assert.equal((await c.send('shop amakas-kicks')).length, 1, 'handed back: Ava answers again');
});
