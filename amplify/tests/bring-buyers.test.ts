import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/growth-action/handler');
const { handler: lookup } = await import('../functions/public-lookup/handler');
const { bringProgress, newBuyers } = await import('../functions/shared/bring-buyers');
const call = (action: string, payload: any, sub = 'seller') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));
const open = (params: any) =>
  Promise.resolve((lookup as any)({ arguments: { kind: 'bringOpened', params }, request: { headers: {} } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));

const deal = (id: string, senderId: string, extra: any = {}) => db.seed('Agreement', {
  id, recipientId: 'seller', senderId, participants: ['seller', senderId], amount: 15000, status: 'RELEASED', storefrontListingId: 'l1',
  createdAt: '2026-11-10T10:00:00Z', fundedAt: '2026-11-10T11:00:00Z', ...extra,
});

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'seller', firstName: 'Bimbo', accountStatus: 'ACTIVE', createdAt: '2025-01-01T00:00:00Z' });
  db.seed('Storefront', { id: 'st', ownerId: 'seller', handle: 'bimbos-bakes', name: 'Bimbo’s Bakes', status: 'LIVE' });
  db.seed('User', { id: 'amaka', legalFirstName: 'Amaka Obi', accountStatus: 'ACTIVE', createdAt: '2026-11-08T00:00:00Z' });
  db.seed('User', { id: 'tobi', firstName: 'Tobi', accountStatus: 'ACTIVE', createdAt: '2024-01-01T00:00:00Z' });
  db.seed('User', { id: 'ngozi', firstName: 'Ngozi', accountStatus: 'ACTIVE', createdAt: '2024-01-01T00:00:00Z' });
  db.seed('User', { id: 'quiet', firstName: 'Quiet', accountStatus: 'ACTIVE', shopRemindersOff: true, createdAt: '2024-01-01T00:00:00Z' });
  deal('d1', 'amaka');
  deal('d2', 'tobi');
  deal('d3', 'tobi', { createdAt: '2026-11-20T10:00:00Z' });
  deal('d4', 'ngozi', { status: 'AWAITING_FUNDING', fundedAt: undefined });
  deal('d5', 'quiet');
});

test('progress counts a buyer whose account is new, and the rewards are counted but not switched on', () => {
  assert.deepEqual(bringProgress(7), { newBuyers: 7, milestone: 10, toward: 7, toNext: 3, milestones: 0, feeFreeEarned: 7, rewardsOpen: false });
  assert.equal(bringProgress(10).feeFreeEarned, 20);
  const users = new Map<string, any>([['amaka', db.table('User').get('amaka')], ['tobi', db.table('User').get('tobi')]]);
  assert.deepEqual(newBuyers(db.rows('Agreement'), users, 'seller').map(b => b.buyerId), ['amaka']);
});

test('customers are first names only, and people who turned shop messages off are left out', async () => {
  const { customers } = await call('bringCustomers', {});
  assert.deepEqual(customers.map((c: any) => [c.firstName, c.orders, c.kind]), [['Tobi', 2, 'BOUGHT'], ['Amaka', 1, 'BOUGHT'], ['Ngozi', 0, 'STARTED']]);
  assert.ok(customers.every((c: any) => !('buyerId' in c) && c.canTell));
});

test('telling customers gives one token each, the shop open is counted once, a payment shows, and a nudge is allowed once', async () => {
  const { customers } = await call('bringCustomers', {});
  const ids = customers.map((c: any) => c.id);
  const told = await call('bringTell', { ids });
  assert.equal(told.handle, 'bimbos-bakes');
  assert.equal(told.sent.length, 3);
  assert.ok(told.sent.every((s: any) => /^[A-Za-z0-9_-]{12}$/.test(s.token)));
  const again = await call('bringTell', { ids });
  assert.equal(again.sent.length, 0, 'the same customer is not told twice within 30 days');
  assert.equal(again.skipped.length, 3);

  const ngozi = told.sent.find((s: any) => s.firstName === 'Ngozi');
  assert.deepEqual(await open({ handle: 'someone-else', token: ngozi.token }), { recorded: false });
  assert.deepEqual(await open({ handle: 'bimbos-bakes', token: ngozi.token }), { recorded: true });
  assert.deepEqual(await open({ handle: 'bimbos-bakes', token: ngozi.token }), { recorded: false }, 'counted once');

  deal('d6', 'tobi', { status: 'FUNDED', fundedAt: new Date(Date.now() + 1000).toISOString(), amount: 22500, createdAt: new Date().toISOString() });
  const status = await call('bringStatus', {});
  assert.equal(status.newBuyers, 1);
  assert.deepEqual([status.told, status.opened, status.paid], [3, 2, 1]);
  const row = (name: string) => status.results.find((r: any) => r.firstName === name);
  assert.equal(row('Tobi').state, 'PAID');
  assert.equal(row('Tobi').amount, 22500);
  assert.equal(row('Ngozi').state, 'OPENED');
  assert.equal(row('Amaka').state, 'SENT');
  assert.equal(row('Amaka').newBuyer, true);

  const nudge = await call('bringNudge', { id: row('Ngozi').id });
  assert.equal(nudge.token, ngozi.token);
  await assert.rejects(call('bringNudge', { id: row('Ngozi').id }), /ALREADY_NUDGED/);
  await assert.rejects(call('bringNudge', { id: row('Tobi').id }), /ALREADY_PAID/);
  await assert.rejects(call('bringNudge', { id: row('Amaka').id }, 'tobi'), /NOT_FOUND/);
});

test('a seller without a live shop is told to open one first', async () => {
  db.seed('Storefront', { id: 'st', ownerId: 'seller', handle: 'bimbos-bakes', name: 'Bimbo’s Bakes', status: 'PAUSED' });
  const { customers } = await call('bringCustomers', {});
  await assert.rejects(call('bringTell', { ids: [customers[0].id] }), /NO_STOREFRONT/);
});

test('people picked from the phone get a message each, with only their first name sent to Cleer', async () => {
  const told = await call('bringTell', { contacts: [{ ref: 'k1', firstName: 'Kemi Adeyemi', phone: '08031234567' }, { ref: 'k2', firstName: '  Ọlá  ' }, { ref: 'k1', firstName: 'Again' }, { ref: 'bad ref!', firstName: 'X' }] });
  assert.deepEqual(told.sent.map((s: any) => [s.id, s.firstName, s.contact]), [['k1', 'Kemi', true], ['k2', 'Ọlá', true]]);
  const saved = db.rows('BringInvite');
  assert.equal(saved.length, 2);
  assert.ok(saved.every((i: any) => i.buyerId.startsWith('contact-') && !JSON.stringify(i).includes('0803')), 'the number never reaches Cleer');
  assert.deepEqual(await open({ handle: 'bimbos-bakes', token: told.sent[0].token }), { recorded: true });
  const status = await call('bringStatus', {});
  assert.deepEqual(status.results.map((r: any) => [r.firstName, r.state]).sort(), [['Kemi', 'OPENED'], ['Ọlá', 'SENT']]);
  await assert.rejects(call('bringTell', { contacts: [] }), /NOTHING_PICKED/);
});
