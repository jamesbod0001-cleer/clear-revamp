import test from 'node:test';
import assert from 'node:assert/strict';
import { chatKey, noteShopChat, sellerDesk, takeKey, takenBy, endTake, TAKE_TTL_SEC, type DeskDeps } from './shop-desk';
import { WhatsAppAssistant, type AssistantDeps } from './assistant';
import { redactForSeller, sellerUnsafe } from './seller-safe';
import type { WaSession } from './store';

/**
 * A seller who took over a buyer's chat (shop-desk.ts) gets the buyer's words, so nothing that could move the buyer's
 * money or open their account may reach them: Cleer codes, PINs, one-time codes, handover codes, bank account and card
 * numbers. The buyer can leave the seller's chat with one word, and a takeover lapses soon after the seller goes quiet.
 */
const NOW = Date.parse('2026-12-21T10:00:00Z');
const THREAD = `wa_${'b'.repeat(64)}`;

function memoryStore() {
  const records = new Map<string, any>(), ttl = new Map<string, number>();
  return {
    records, ttl,
    putRecord: async (id: string, item: Record<string, unknown>, ttlSec: number) => { records.set(id, { ...item, id }); ttl.set(id, ttlSec); },
    putNew: async (id: string, item: Record<string, unknown>) => { if (records.has(id)) return false; records.set(id, { ...item, id }); return true; },
    record: async (id: string) => records.get(id) ?? null,
    moveRecord: async () => false,
    addToSet: async (id: string, value: string) => { const r = records.get(id) ?? { id, ids: new Set<string>() }; r.ids.add(value); records.set(id, r); },
    setMembers: async (id: string) => [...(records.get(id)?.ids ?? [])] as string[],
    deleteRecord: async (id: string) => { records.delete(id); },
  };
}

function takenChat() {
  let session: WaSession | null = null; const sent: any[] = []; let i = 0;
  const store = memoryStore();
  const d: AssistantDeps = {
    store: { claim: async () => true, link: async () => null, linkNumber: async () => '', newLinkToken: async () => 'tok'.padEnd(22, 'x'),
      unlinkNumber: async () => {}, session: async () => session, saveSession: async (_n, s) => { session = s; }, clearSession: async () => { session = null; } },
    threads: { thread: async () => ({ status: 'AI' }), reply: async r => { sent.push(r); }, setAssistantState: async () => {} },
    deals: async () => [], deal: async () => null, act: async () => { throw Error('no writes'); }, limit: async () => true,
    webBase: 'https://testing.cleerpayments.com', now: () => NOW,
    commerce: async () => ({ text: 'Amaka’s Kicks · 3 sneakers in size 43', session: { step: 'shop_scope', draft: { handle: 'amakas-kicks', sellerId: 'seller-1' } } }),
    shopChats: { taken: id => takenBy(store, id), note: (s, t, b, l) => noteShopChat(store, s, t, b, l, NOW), end: (t, s) => endTake(store, t, s) },
  };
  const send = async (text: string) => {
    const before = sent.length;
    await new WhatsAppAssistant(d).handle({ messageId: `m${++i}`, threadId: THREAD, number: '+2348031111111', name: 'Tunde Adebayo', text });
    return sent.slice(before).map(r => r.text as string);
  };
  const lines = async () => ((await store.record(chatKey('seller-1', THREAD)))?.messages ?? []).map((m: any) => m.text as string);
  return { send, store, lines, take: () => store.putRecord(takeKey(THREAD), { sellerId: 'seller-1', handle: 'amakas-kicks' }, TAKE_TTL_SEC) };
}

const SENSITIVE = ['4821', '482913', 'my pin is 1234', 'OTP: 482913', 'the code is 7731 abeg', 'handover code 552901',
  'Send it to 0123456789 GTBank', 'acct 0123 456 789', '4111 1111 1111 1111', '5399-8312-3456-7890', 'HEAD45', 'pay code head 45',
  'ABCD-1234', 'abcd-1234-wxyz', 'password: hunter2', 'my BVN 22212345678'];
const ORDINARY = ['Do you have it in black?', 'Can you do ₦15,000?', 'size 43 please', 'I can pay 25k', 'Call me on 08031234567',
  'My number is +2348031234567', 'Is it iPhone 13 or 14?', 'Deliver to 12 Allen Avenue, Ikeja'];

test('sensitive things are never passed to a seller who took the chat over; the buyer is warned instead', async () => {
  for (const text of SENSITIVE) {
    const c = takenChat(); await c.take();
    const reply = await c.send(text);
    const kept = await c.lines();
    assert.equal(kept.length, 1, text);
    assert.doesNotMatch(kept[0], /\d{3}|head|abcd|hunter/i, `nothing of "${text}" reaches the seller`);
    assert.match(kept[0], /hidden by Cleer/i);
    assert.equal(reply.length, 1, text);
    assert.match(reply[0], /didn’t pass that to the shop/);
    assert.match(reply[0], /\*END\*/);
  }
});

test('ordinary words still go to the seller as typed, with no reply from Cleer', async () => {
  for (const text of ORDINARY) {
    const c = takenChat(); await c.take();
    assert.deepEqual(await c.send(text), [], text);
    assert.deepEqual(await c.lines(), [text]);
  }
});

test('END takes the buyer out of the seller’s chat: Ava answers again and the seller is told', async () => {
  const c = takenChat(); await c.take();
  const said = await c.send('END');
  assert.equal(said.length, 1);
  assert.match(said[0], /no longer chatting with the shop/i);
  assert.equal(await takenBy(c.store, THREAD), null);
  assert.match((await c.lines()).at(-1)!, /buyer ended the chat/i);
  assert.equal((await c.send('shop amakas-kicks')).length, 1, 'Ava answers again');
});

test('STOP also ends the seller’s chat', async () => {
  const c = takenChat(); await c.take();
  await c.send('STOP');
  assert.equal(await takenBy(c.store, THREAD), null);
});

test('the seller’s inbox never keeps a code or account number, even from chats Ava is answering', async () => {
  const store = memoryStore();
  await noteShopChat(store, 'seller-1', THREAD, 'Tunde A.', [
    { who: 'buyer', text: 'my otp is 123456', at: '2026-12-21T09:58:00Z' },
    { who: 'ava', text: 'Pay ₦25,000 into 9912345678 (Wema Bank).', at: '2026-12-21T09:58:00Z' },
    { who: 'buyer', text: 'size 43 in white', at: '2026-12-21T09:58:00Z' },
  ], NOW);
  const kept = (await store.record(chatKey('seller-1', THREAD))).messages.map((m: any) => m.text);
  assert.doesNotMatch(kept[0], /123456/);
  assert.doesNotMatch(kept[1], /9912345678/);
  assert.match(kept[1], /₦25,000/, 'the price stays');
  assert.equal(kept[2], 'size 43 in white');
});

test('a takeover tells the buyer how to leave, and lapses 2 hours after the seller’s last message', async () => {
  const store = memoryStore(), sent: any[] = [];
  let now = NOW;
  const d = { store, orders: {} as any, limit: async () => true, now: () => now,
    reply: async (input: any) => { sent.push(input); return {}; },
    shop: async () => ({ name: 'Amaka’s Kicks', handle: 'amakas-kicks' }), buyerLabel: async () => 'Tunde A.',
    deal: async () => null, shipment: async () => null } as DeskDeps;
  await noteShopChat(store, 'seller-1', THREAD, 'Tunde A.', [{ who: 'buyer', text: 'hi', at: '2026-12-21T09:58:00Z' }], NOW);
  await sellerDesk('takeOver', 'seller-1', { threadId: THREAD }, d);
  assert.equal(TAKE_TTL_SEC, 2 * 3600);
  assert.equal(store.ttl.get(takeKey(THREAD)), TAKE_TTL_SEC);
  assert.equal(sent.length, 1);
  assert.match(sent[0].text, /Amaka’s Kicks is answering you here/);
  assert.match(sent[0].text, /Never send a PIN, a code, or bank or card details/);
  assert.match(sent[0].text, /\*END\*/);
  const firstAt = store.records.get(takeKey(THREAD)).at;
  now += 3600_000;
  await sellerDesk('send', 'seller-1', { threadId: THREAD, text: 'Yes I have it', requestId: 'req-00001' }, d);
  assert.notEqual(store.records.get(takeKey(THREAD)).at, firstAt, 'each seller message restarts the 2 hours');
});

test('the checks, on their own', () => {
  for (const t of SENSITIVE) assert.equal(sellerUnsafe(t), true, t);
  for (const t of ORDINARY) assert.equal(sellerUnsafe(t), false, t);
  assert.equal(redactForSeller('Call me on 08031234567'), 'Call me on 08031234567');
});

// Product and model names typed as one word are not codes. Cleer's own pay codes are 2 to 4 letters from the item's
// title and 2 or 3 digits (pay-code-guard.ts payCodeFor: HEAD45, IPHO123), PINs and one-time codes are digits.
const PRODUCT_NAMES = ['iPhone13', 'PS5', 'S23Ultra', 'iPhone13 Pro Max please', 'Do you have a discount code for iPhone13?',
  'Any promo code for the S23Ultra?', 'Is there a code for iPhone 13?', 'Samsung A54, what’s the code?', 'PS5 promo code',
  'Galaxy S23 Ultra code', 'MacBookPro14', 'AirPods2 code'];
const STILL_CODES = ['HEAD45', 'IPHO123', 'head 45 is the pay code', 'my otp is 482913', 'pin1234', 'OTP482913', 'code: 7731',
  'cvv 123', 'handover552901', 'PS5 code is 482913', 'acct0123456789', 'BVN22212345678', 'card4111111111111111', 'the handover code is 552 901'];

test('product and model names typed as one word reach the seller; real codes still don’t', () => {
  for (const t of PRODUCT_NAMES) assert.equal(redactForSeller(t), t, t);
  for (const t of STILL_CODES) {
    const out = redactForSeller(t);
    assert.match(out, /hidden by Cleer/, t);
    assert.doesNotMatch(out, /\d{3}|head|ipho/i, `nothing of "${t}" that matters is left`);
  }
  assert.equal(redactForSeller('PS5 code is 482913'), 'PS5 code is [hidden by Cleer]');
});
