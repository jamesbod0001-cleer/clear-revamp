import test from 'node:test';
import assert from 'node:assert/strict';
import { DeleteCommand, GetCommand, PutCommand } from '@aws-sdk/lib-dynamodb';
import { FakeDb } from '../../test-support/fake-backend';
import { askShopForBuyer, markShopAsk, openRequests, updateShop } from './product-requests';
import { plainAnswer, sendShopAsk, shopReplyTurn, shopStopTurn, ShopAskStore, SHOP_REPLIES, type ShopAskEvent } from './shop-ask';
import { WhatsAppAssistant, type AssistantDeps, type Incoming } from './wa-bot/assistant';
import { WaStore } from './wa-bot/store';
import { RULES } from './rules';

const PLACE = 'ChIJ-kemi-phones-0001', SHOP = '+2348030000001';
const t0 = Date.parse('2026-12-14T09:00:00.000Z');

function kv() {
  const rows = new Map<string, any>();
  return { rows, async send(c: any) {
    const i = c.input;
    if (c instanceof GetCommand) return { Item: rows.get(i.Key.id) };
    if (c instanceof DeleteCommand) { rows.delete(i.Key.id); return {}; }
    if (c instanceof PutCommand) {
      if (i.ConditionExpression === 'attribute_not_exists(id)' && rows.has(i.Item.id)) { const e = new Error('cond'); e.name = 'ConditionalCheckFailedException'; throw e; }
      rows.set(i.Item.id, { ...i.Item }); return {};
    }
    throw new Error('unexpected command');
  } };
}

function setup(on = true) {
  const table = kv(); let now = t0;
  const store = new ShopAskStore(table, 'table', () => now);
  if (on) table.rows.set('CONFIG#shopAsk', { id: 'CONFIG#shopAsk', template: 'tpl-shop-ask-01' });
  const db = new FakeDb(); const client = db.client() as any;
  const templates: any[] = []; const counts = new Map<string, number>(); const sends: ShopAskEvent[] = [];
  const limit = async (name: string, subject: string, max: number) => { const k = `${name}#${subject}`; counts.set(k, (counts.get(k) ?? 0) + 1); return counts.get(k)! <= max; };
  const deps = { store, mark: (ask: any, r: any) => markShopAsk(client, ask, r, new Date(now)), now: () => now,
    template: async (to: string, id: string, data: Record<string, string>) => { templates.push({ to, id, data }); } };
  // growth-action hands the question to the assistant; here it is sent straight away.
  const ask = (sub: string, p: any) => askShopForBuyer(client, sub, p, { store, limit,
    send: async a => { sends.push({ kind: 'shopAsk', ...a }); await sendShopAsk({ kind: 'shopAsk', ...a }, deps); } }, new Date(now));
  return { table, store, db, client, templates, sends, deps, ask, tick: (ms: number) => { now += ms; } };
}
const google = [{ id: PLACE, name: 'Kemi Phones', phone: SHOP }];

test('off until a template is saved: nothing is recorded and nothing is sent', async () => {
  const h = setup(false);
  await h.store.rememberShops(google);
  await assert.rejects(h.ask('buyer', { item: 'iPhone 13', placeId: PLACE }), /NOT_AVAILABLE/);
  assert.equal(h.templates.length, 0);
  assert.equal((await openRequests(h.client, 'buyer')).length, 0);
});

test('only a shop Google gave a mobile number for can be asked, never a number the app sends', async () => {
  const h = setup();
  await h.store.rememberShops([...google, { id: 'ChIJ-landline-000002', name: 'Old Shop', phone: '+23412345678' }]);
  await assert.rejects(h.ask('buyer', { item: 'iPhone 13', placeId: 'ChIJ-not-searched-0003', shop: { phone: '+2348099999999' }, phone: '+2348099999999' }), /SHOP_UNKNOWN/);
  await assert.rejects(h.ask('buyer', { item: 'iPhone 13', placeId: 'ChIJ-landline-000002' }), /SHOP_UNKNOWN/);
  assert.equal(h.templates.length, 0);
});

test('Cleer sends one template naming the shop, area and item; the buyer’s words are stripped of numbers and links', async () => {
  const h = setup();
  await h.store.rememberShops(google);
  const r = await h.ask('buyer', { item: 'iPhone 13 *Pro* call 0803 123 4567 or visit scam.com', area: 'Ikeja', placeId: PLACE });
  assert.deepEqual(h.templates, [{ to: SHOP, id: 'tpl-shop-ask-01', data: { '1': 'Kemi Phones', '2': 'Ikeja', '3': 'iPhone 13 Pro call or visit' } }]);
  assert.equal(r!.shops[0].state, 'ASKED');
  assert.ok(r!.shops[0].cleerAskedAt);
  assert.equal((await h.store.pending(SHOP)).length, 1);
  await assert.rejects(h.ask('buyer', { item: 'iPhone 13 Pro call or visit', placeId: PLACE }), /ALREADY_ASKED/);
  assert.equal(h.templates.length, 1);
});

test('a shop that said STOP is never messaged again, and buyers waiting on it are told to call', async () => {
  const h = setup();
  await h.store.rememberShops(google);
  await h.ask('buyer', { item: 'iPhone 13', placeId: PLACE });
  await shopStopTurn(SHOP, h.deps);
  const [req] = await openRequests(h.client, 'buyer');
  assert.match(req.shops[0].reply!, /Call them instead/);
  assert.equal((await h.store.pending(SHOP)).length, 0);
  await assert.rejects(h.ask('other', { item: 'Samsung TV', placeId: PLACE }), /SHOP_OPTED_OUT/);
  assert.equal(h.templates.length, 1);
});

test('daily limits: per buyer, and per shop across all buyers', async () => {
  const h = setup();
  const many = Array.from({ length: RULES.shopAsk.perBuyerDay + 1 }, (_, i) => ({ id: `ChIJ-shop-number-${String(i).padStart(4, '0')}`, name: `Shop ${i}`, phone: `+23480300010${String(i).padStart(2, '0')}` }));
  for (let i = 0; i < many.length; i += 10) await h.store.rememberShops(many.slice(i, i + 10));
  for (let i = 0; i < RULES.shopAsk.perBuyerDay; i++) await h.ask('buyer', { item: `Item number ${String.fromCharCode(65 + i)}`, placeId: many[i].id });
  await assert.rejects(h.ask('buyer', { item: 'One more thing', placeId: many[RULES.shopAsk.perBuyerDay].id }), /TOO_MANY/);
  await h.store.rememberShops(google);
  for (let i = 0; i < RULES.shopAsk.perShopDay; i++) await h.ask(`b${i}`, { item: 'iPhone 13', placeId: PLACE });
  await assert.rejects(h.ask('b9', { item: 'iPhone 13', placeId: PLACE }), /SHOP_BUSY/);
});

test('a shop with a question unanswered is not sent another: the next waits and is asked when it replies', async () => {
  const h = setup();
  await h.store.rememberShops(google);
  await h.ask('ada', { item: 'iPhone 13', placeId: PLACE });
  await h.ask('bola', { item: 'Samsung TV', placeId: PLACE });
  assert.equal(h.templates.length, 1, 'one unanswered Cleer message at most');
  const asks = await h.store.pending(SHOP);
  assert.deepEqual(asks.map(a => a.item), ['iPhone 13', 'Samsung TV']);
  const said = await shopReplyTurn(SHOP, 'Yes', asks, h.deps);
  assert.equal(said[0], SHOP_REPLIES.thanksYes);
  assert.match(said[1], /Another customer is looking for \*Samsung TV\*/);
  assert.match(said[1], /Reply STOP/);
  assert.equal((await openRequests(h.client, 'ada'))[0].shops[0].state, 'HAS_IT');
  assert.equal((await openRequests(h.client, 'bola'))[0].shops[0].state, 'ASKED');
  const notice = h.db.rows('Activity').find((a: any) => a.userId === 'ada');
  assert.match(JSON.stringify(notice), /Kemi Phones has it/);
  await shopReplyTurn(SHOP, 'e no dey', await h.store.pending(SHOP), h.deps);
  assert.equal((await openRequests(h.client, 'bola'))[0].shops[0].state, 'NO');
  assert.equal((await h.store.pending(SHOP)).length, 0);
});

test('an answer that is not a plain yes or no is asked once more, then passed to the buyer in the shop’s words (cleaned)', async () => {
  const h = setup();
  await h.store.rememberShops(google);
  await h.ask('ada', { item: 'iPhone 13', placeId: PLACE });
  assert.deepEqual(await shopReplyTurn(SHOP, 'which colour?', await h.store.pending(SHOP), h.deps), [SHOP_REPLIES.again('iPhone 13')]);
  const said = await shopReplyTurn(SHOP, 'only the 64GB, call me on 08031234567', await h.store.pending(SHOP), h.deps);
  assert.match(said[0], /passed your message/);
  const shop = (await openRequests(h.client, 'ada'))[0].shops[0];
  assert.equal(shop.state, 'ASKED');
  assert.equal(shop.reply, 'only the 64GB, call me on');
});

test('the reader decides a longer answer; the buyer still sees the words', async () => {
  const h = setup();
  await h.store.rememberShops(google);
  await h.ask('ada', { item: 'iPhone 13', placeId: PLACE });
  await shopReplyTurn(SHOP, 'Yes we have it, 128GB is 650k', await h.store.pending(SHOP), { ...h.deps, read: async () => 'HAS_IT' });
  const shop = (await openRequests(h.client, 'ada'))[0].shops[0];
  assert.equal(shop.state, 'HAS_IT');
  assert.equal(shop.reply, 'Yes we have it, 128GB is 650k');
});

test('a message Termii did not take marks the ask as failed, so the buyer can ask themselves; a retry is allowed', async () => {
  const h = setup();
  await h.store.rememberShops(google);
  h.deps.template = async () => { throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED'); };
  await h.ask('ada', { item: 'iPhone 13', placeId: PLACE });
  // The send happens after the ask is recorded, so the failure shows the next time the request is read.
  assert.equal((await openRequests(h.client, 'ada'))[0].shops[0].cleerFailed, true);
  assert.equal((await h.store.pending(SHOP)).length, 0);
  h.deps.template = async (to, id, data) => { h.templates.push({ to, id, data }); };
  await h.ask('ada', { item: 'iPhone 13', placeId: PLACE });
  assert.equal((await openRequests(h.client, 'ada'))[0].shops[0].cleerFailed, false);
  assert.equal(h.templates.length, 1);
});

test('a late reply changes nothing on a closed request, and never undoes a deal the buyer set up', async () => {
  const h = setup();
  await h.store.rememberShops(google);
  const r = await h.ask('ada', { item: 'iPhone 13', placeId: PLACE });
  const ask = (await h.store.pending(SHOP))[0];
  assert.equal(await markShopAsk(h.client, { ...ask, ownerId: 'someone-else' }, { verdict: 'HAS_IT' }), null, 'only the request the question was recorded on');
  await updateShop(h.client, 'ada', { id: r!.id, shopKey: r!.shops[0].key, state: 'HAS_IT' });
  h.db.rows('ProductRequest')[0].shops = JSON.stringify([{ ...JSON.parse(h.db.rows('ProductRequest')[0].shops)[0], agreementId: 'deal-1' }]);
  await markShopAsk(h.client, ask, { verdict: 'NO' });
  assert.equal((await openRequests(h.client, 'ada'))[0].shops[0].state, 'HAS_IT');
});

test('plain answers, including Pidgin; anything with a condition is not plain', () => {
  for (const yes of ['Yes', 'yes o', 'We have it.', 'e dey', 'Available', '👍']) assert.equal(plainAnswer(yes), 'HAS_IT', yes);
  for (const no of ['No', 'e no dey', 'Out of stock', 'we don’t have it', 'finished']) assert.equal(plainAnswer(no), 'NO', no);
  for (const other of ['yes but only 64GB', 'how much?', 'hello', 'no problem, come tomorrow']) assert.equal(plainAnswer(other), null, other);
});

test('in the chat: a shop’s answer is read, not met with the connect card; STOP is honoured; others are untouched', async () => {
  const h = setup();
  await h.store.rememberShops(google);
  await h.ask('ada', { item: 'iPhone 13', placeId: PLACE });
  const wa = new WaStore(h.table, 'table', () => t0);
  const sent: any[] = [];
  const deps: AssistantDeps = { store: wa, threads: { thread: async () => ({ id: 't', status: 'WAITING_HUMAN' }), reply: async r => { sent.push(r); }, setAssistantState: async () => {} },
    deals: async () => [], deal: async () => null, act: async () => '', limit: async () => true, webBase: 'https://testing.cleerpayments.com', shop: h.deps };
  let n = 0;
  const say = (number: string, text: string) => new WhatsAppAssistant(deps).handle({ messageId: `m${n++}`, threadId: 't', number, name: 'Shop', text } as Incoming);
  await say(SHOP, 'Yes');
  assert.match(sent[0].text, /We’ve told the customer/);
  assert.doesNotMatch(sent[0].text, /\/w\//, 'no connect link');
  assert.equal((await openRequests(h.client, 'ada'))[0].shops[0].state, 'HAS_IT');
  await say(SHOP, 'hello');
  assert.match(sent[1].text, /\/w\//, 'with nothing waiting, the number is treated like any other');
  await say('+2348035550000', 'stop');
  assert.equal(sent[2].text, SHOP_REPLIES.stopped);
  assert.equal(await h.store.stopped('+2348035550000'), true);
});
