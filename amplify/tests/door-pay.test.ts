import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Pay on delivery by QR (owner, 28 Dec 2026): the buyer pays at the door through the normal checkout; the seller and
// the rider's public page say "paid" only from the deal's verified funding. No payment call is made anywhere here:
// the tests only read and write the fake tables, and fetch is replaced so any outside call would fail the test.

process.env.PUBLIC_WEB_BASE = 'https://testing.cleerpayments.com';
globalThis.fetch = (async (url: string) => { throw new Error(`No outside calls in these tests (${url})`); }) as any;
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: delivery } = await import('../functions/delivery-action/handler');
const { handler: lookup } = await import('../functions/public-lookup/handler');
const { assertPayable } = await import('../functions/shared/payment-eligibility');
const door = await import('../functions/shared/door-pay');
const { doorPayRefusal, doorRiderView, paidVerified, issueDoorRiderLink, DOOR_RIDER_LINK_MS } = door;

const ID = 'doorpay-0001', CODE = 'CLR-DPAY';
const BASE = 'https://testing.cleerpayments.com';

function seed(over: Record<string, unknown> = {}) {
  db.seed('User', { id: 'buyer', firstName: 'Bisi', lastName: 'Adeyemi', phoneNumber: '+2348012345678', accountStatus: 'ACTIVE', lifetimeVolume: 0, reservedVolume: 0 });
  db.seed('User', { id: 'seller', firstName: 'Tunde', lastName: 'Bello', accountStatus: 'ACTIVE', lifetimeVolume: 0, reservedVolume: 0 });
  return db.seed('Agreement', {
    id: ID, shortCode: CODE, amount: 25000, currency: 'NGN', category: 'physical_goods', disbursementType: 'ONE_TIME', status: 'AWAITING_FUNDING',
    senderId: 'buyer', recipientId: 'seller', initiatorId: 'seller', initiatorRole: 'RECIPIENT', participants: ['buyer', 'seller'],
    description: 'Blue Nike trainers, size 42', feeBearer: 'RECIPIENT', acceptedAt: new Date().toISOString(), payBy: new Date(Date.now() + 86_400_000).toISOString(),
    recipientAccountNumber: '0123456789', recipientBankCode: '058', deliveryChoice: 'SELF',
    // Private: must never reach the rider's page.
    deliveryDropoff: 'sealed:12 Admiralty Way, Lekki', invitedPhone: '+2348012345678', ...over,
  });
}
const deal = () => db.table('Agreement').get(ID)!;
const act = (action: string, payload: any = {}, sub = 'buyer', agreementId = ID) =>
  Promise.resolve(delivery({ identity: { sub }, arguments: { agreementId, action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));
const publicView = (shortCode: string, token: string) =>
  Promise.resolve(lookup({ arguments: { kind: 'doorPayView', params: { shortCode, token } } } as any)).then(r => JSON.parse(r as string));
/** What the payment webhook's settlement leaves after the bank confirmed the charge (payment-settlement.ts). */
function bankConfirms(agreementId = ID) {
  db.seed('Transaction', { id: `tx-${agreementId}`, agreementId, type: 'CHARGE', status: 'SUCCESSFUL', amount: 25000, reference: `ref-${agreementId}` });
  db.seed('Agreement', { ...db.table('Agreement').get(agreementId), status: 'FUNDED', fundedAt: new Date().toISOString() });
}
async function riderLink(sub = 'seller') {
  await act('doorPayChoose', { on: true });
  return act('doorPayRiderLink', {}, sub);
}

beforeEach(() => { db.tables.clear(); seed(); });

test('pay at the door is offered only on an unpaid one-payment goods deal the seller brings themselves', () => {
  const a = deal();
  assert.equal(doorPayRefusal(a), null);
  assert.equal(doorPayRefusal({ ...a, deliveryChoice: null, deliveryDropoff: null }), null, 'meetup or own rider, chosen after payment');
  assert.equal(doorPayRefusal({ ...a, deliveryChoice: null }), 'DELIVERY_NOT_SET', 'the buyer gave an address and the seller hasn’t chosen yet');
  assert.equal(doorPayRefusal({ ...a, deliveryFeeState: 'QUOTED', deliveryChoice: null, deliveryQuote: JSON.stringify({ provider: 'own_rider' }) }), null, 'the shop’s own rider');
  assert.equal(doorPayRefusal({ ...a, deliveryChoice: 'COURIER' }), 'COURIER');
  assert.equal(doorPayRefusal({ ...a, deliveryFeeState: 'QUOTED', deliveryChoice: null, deliveryQuote: JSON.stringify({ provider: 'gig' }) }), 'COURIER');
  assert.equal(doorPayRefusal({ ...a, status: 'FUNDED' }), 'NOT_UNPAID');
  assert.equal(doorPayRefusal({ ...a, goodsDestination: 'shippedAbroad' }), 'NOT_OFFERED');
  assert.equal(doorPayRefusal({ ...a, disbursementType: 'MILESTONES' }), 'NOT_OFFERED');
  assert.equal(doorPayRefusal({ ...a, category: 'services_work' }), 'NOT_OFFERED');
});

test('only the buyer chooses; the choice is its own row keyed by the deal, and the seller is told', async () => {
  await assert.rejects(act('doorPayChoose', { on: true }, 'seller'), /FORBIDDEN/);
  await assert.rejects(act('doorPayChoose', { on: true }, 'stranger'), /NOT_FOUND/);
  assert.deepEqual(await act('doorPayChoose', { on: true }), { chosen: true });
  assert.equal(db.table('DoorPay').get(ID)!.status, 'ON');
  assert.equal(deal().doorPay, undefined, 'nothing is written on the Agreement');
  assert.ok(db.rows('Activity').some(r => r.userId === 'seller' && /pay at the door/.test(r.heading)));
  const seen = await act('doorPayStatus', {}, 'seller');
  assert.equal(seen.chosen, true);
  assert.equal(seen.state, 'WAITING');
  assert.equal(seen.paid, false);
  assert.equal(seen.amount, 25000);
  assert.equal(seen.item, 'Blue Nike trainers, size 42');
  // A courier deal can't be chosen.
  db.seed('Agreement', { ...deal(), deliveryChoice: 'COURIER' });
  db.table('DoorPay').clear();
  await assert.rejects(act('doorPayChoose', { on: true }), /COURIER/);
});

test('a valid rider link shows the QR’s pay link, amount and item, and nothing private', async () => {
  const link = await riderLink();
  assert.match(link.token, /^[A-Za-z0-9_-]{32}$/);
  assert.equal(link.path, `/door/${CODE}/${link.token}`);
  assert.notEqual(db.table('DoorPay').get(ID)!.riderTokenHash, link.token, 'only the hash is kept');
  const view = await publicView(CODE, link.token);
  assert.equal(view.state, 'WAITING');
  assert.equal(view.amount, 25000);
  assert.equal(view.item, 'Blue Nike trainers, size 42');
  assert.equal(view.payUrl, `${BASE}/agreements/details/${ID}?action=pay`, 'the deal’s normal pay link');
  assert.deepEqual(Object.keys(view).sort(), ['amount', 'currency', 'expiresAt', 'item', 'payUrl', 'state']);
  const text = JSON.stringify(view);
  for (const secret of ['Bisi', 'Adeyemi', '2348012345678', '8012345678', 'Admiralty', 'Lekki', 'buyer', 'Tunde', '0123456789']) assert.ok(!text.includes(secret), `leaked ${secret}`);
  // The link checker knows it.
  const checked = JSON.parse(await lookup({ arguments: { kind: 'verifyLink', params: { url: `${BASE}${link.path}` } } } as any) as string);
  assert.equal(checked.status, 'GENUINE');
});

test('a link opens only its own deal: another deal, a wrong token or a replaced link get nothing', async () => {
  const link = await riderLink();
  db.seed('Agreement', { ...deal(), id: 'doorpay-0002', shortCode: 'CLR-OTHR' });
  assert.deepEqual(await publicView('CLR-OTHR', link.token), { state: 'NOT_FOUND' }, 'token of deal 1 on deal 2');
  assert.deepEqual(await publicView(CODE, 'A'.repeat(32)), { state: 'NOT_FOUND' });
  assert.deepEqual(await publicView(CODE, 'short'), { state: 'NOT_FOUND' });
  assert.deepEqual(await publicView('NO-SUCH', link.token), { state: 'NOT_FOUND' });
  const second = await act('doorPayRiderLink', {}, 'seller');
  assert.deepEqual(await publicView(CODE, link.token), { state: 'NOT_FOUND' }, 'the old link stops when a new one is made');
  assert.equal((await publicView(CODE, second.token)).state, 'WAITING');
  // Only the seller makes one.
  await assert.rejects(act('doorPayRiderLink', {}, 'buyer'), /FORBIDDEN/);
});

test('a link stops working 48 hours after it was made', async () => {
  const link = await riderLink();
  const made = Date.parse(db.table('DoorPay').get(ID)!.riderLinkAt);
  assert.equal((await doorRiderView(db.client(), CODE, link.token, BASE, made + DOOR_RIDER_LINK_MS - 1000)).state, 'WAITING');
  assert.deepEqual(await doorRiderView(db.client(), CODE, link.token, BASE, made + DOOR_RIDER_LINK_MS + 1), { state: 'EXPIRED' });
});

test('once paid the link only says paid: no QR, no amount, and no new link can be made', async () => {
  const link = await riderLink();
  bankConfirms();
  assert.deepEqual(await publicView(CODE, link.token), { state: 'PAID' });
  const seller = await act('doorPayStatus', {}, 'seller');
  assert.equal(seller.state, 'PAID');
  assert.equal(seller.paid, true);
  assert.equal(seller.riderLinkExpiresAt, null);
  await assert.rejects(act('doorPayRiderLink', {}, 'seller'), /ALREADY_PAID/);
});

test('cancelled, or turned off by the buyer: the link is closed', async () => {
  const link = await riderLink();
  await act('doorPayChoose', { on: false });
  assert.deepEqual(await publicView(CODE, link.token), { state: 'CLOSED' });
  await assert.rejects(act('doorPayRiderLink', {}, 'seller'), /NOT_CHOSEN/);
  const again = await riderLink();
  db.seed('Agreement', { ...deal(), status: 'CANCELLED' });
  assert.deepEqual(await publicView(CODE, again.token), { state: 'CLOSED' });
});

test('paid is read only from verified funding, never from a pending charge or a status alone', async () => {
  const link = await riderLink();
  // The buyer started a checkout: a pending charge is not money.
  db.seed('Transaction', { id: 'tx-pending', agreementId: ID, type: 'CHARGE', status: 'PENDING', amount: 25000 });
  assert.equal(await paidVerified(db.client(), deal()), false);
  assert.equal((await publicView(CODE, link.token)).state, 'WAITING');
  // A successful row with the deal still unpaid (settlement not run): still not paid.
  db.seed('Transaction', { id: 'tx-early', agreementId: ID, type: 'CHARGE', status: 'SUCCESSFUL', amount: 25000 });
  assert.equal(await paidVerified(db.client(), deal()), false);
  db.table('Transaction').delete('tx-early');
  // A funded status with no successful charge on record (or a refund row only): not paid either.
  db.seed('Agreement', { ...deal(), status: 'FUNDED', fundedAt: new Date().toISOString() });
  db.seed('Transaction', { id: 'tx-refund', agreementId: ID, type: 'REFUND', status: 'SUCCESSFUL', amount: 25000 });
  assert.equal(await paidVerified(db.client(), deal()), false);
  assert.notEqual((await publicView(CODE, link.token)).state, 'PAID');
  assert.equal((await act('doorPayStatus', {}, 'seller')).paid, false);
  // Another deal's charge doesn't count.
  db.seed('Transaction', { id: 'tx-other', agreementId: 'doorpay-0002', type: 'CHARGE', status: 'SUCCESSFUL', amount: 25000 });
  assert.equal(await paidVerified(db.client(), deal()), false);
  bankConfirms();
  assert.equal(await paidVerified(db.client(), deal()), true);
  assert.equal(await issueDoorRiderLink(db.client(), deal(), 'seller').catch((e: Error) => e.message.split('|')[0]), 'ALREADY_PAID');
});

test('scanning after the buyer has paid can’t charge twice: checkout refuses a paid deal', async () => {
  await riderLink();
  bankConfirms();
  await assert.rejects(assertPayable(db.client(), deal(), 'buyer'), /NOT_PAYABLE/);
  // Before payment the same deal is payable through the usual checkout.
  db.tables.clear(); seed();
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', userId: 'seller', accountName: 'Tunde Bello' });
  await assertPayable(db.client(), deal(), 'buyer');
});
