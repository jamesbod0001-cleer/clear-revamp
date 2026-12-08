import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// A courier price goes on a deal in the same write that creates it: if the price is no good, no deal is made.
// Send funds is priced while the buyer creates the deal, and the seller settles courier details while accepting.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: delivery } = await import('../functions/delivery-action/handler');
const { handler: shop } = await import('../functions/storefront-action/handler');
const { handler: growth } = await import('../functions/growth-action/handler');
const { handler: write } = await import('../functions/client-write/handler');
const { courierOnAccept } = await import('../functions/join-agreement/handler');
const { verifyPrequote, signPrequote } = await import('../functions/shared/courier-quote');

const KEY = 'key';
const parse = (r: unknown) => JSON.parse(r as string);
const dlv = async (action: string, payload: any = {}, sub = 'buyer', agreementId = '-') =>
  parse(await Promise.resolve(delivery({ identity: { sub }, arguments: { agreementId, action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})));
const store = async (action: string, payload: any, sub = 'buyer') => parse(await shop({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } } as any));
const grow = async (action: string, payload: any, sub = 'buyer') => parse(await Promise.resolve(growth({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})));
const create = async (input: any, sub = 'buyer') => parse(await write({ identity: { sub }, arguments: { action: 'createAgreement', input: JSON.stringify(input) } } as any));
const deals = () => db.rows('Agreement');
const pickup = { name: 'Ada Stores', address: '12 Allen Avenue, Ikeja', state: 'Lagos', phone: '+2348012345678' };
const dropoff = { name: 'Buyer Person', address: '5 Bode Thomas Street, Surulere', state: 'Lagos', phone: '08098765432' };
const expired = (token: string) => { const { exp: _e, v: _v, ...rest } = verifyPrequote(KEY, token); return signPrequote(KEY, rest, null, Date.now() - 31 * 60_000); };

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Ada', kycTier: 'NIN', accountStatus: 'ACTIVE', lifetimeVolume: 0, reservedVolume: 0, completedCount: 5, trustScore: 70 });
  db.seed('User', { id: 'seller', firstName: 'Tunde', kycTier: 'NIN', accountStatus: 'ACTIVE', lifetimeVolume: 0, reservedVolume: 0, completedCount: 5, trustScore: 70,
    phoneNumber: '+2348030000000', isPhoneVerified: true, courierPickup: JSON.stringify(pickup) });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '044', userId: 'seller', accountName: 'Tunde', createdAt: '2026-11-01T00:00:00Z' });
  db.seed('Storefront', { id: 'shop', ownerId: 'seller', status: 'LIVE', pickupPlace: JSON.stringify(pickup), courierReady: true });
  db.seed('Listing', { id: 'l1', storefrontId: 'shop', ownerId: 'seller', title: 'Shoes', price: 10000, category: 'physical_goods', active: true, deliveryMethods: ['COURIER'], weightKg: 1.5 });
  db.seed('PaymentLink', { id: 'link', ownerId: 'seller', title: 'Phone', amount: 5000, active: true, category: 'physical_goods', deliveryEnabled: true, pickupPlace: JSON.stringify(pickup), weightKg: 2 });
});

test('shop: the courier price is on the deal from the moment it exists, and a bad price makes no deal', async () => {
  const q = (await dlv('prequote', { listingId: 'l1', quantity: 2, dropoff })).quotes[0];
  await assert.rejects(store('buyListing', { listingId: 'l1', quantity: 2, quoteToken: expired(q.quoteToken) }), /QUOTE_EXPIRED/);
  await assert.rejects(store('buyListing', { listingId: 'l1', quantity: 1, quoteToken: q.quoteToken }), /QUOTE_INVALID/); // priced for two
  await assert.rejects(store('buyListing', { listingId: 'l1', quantity: 2, quoteToken: q.quoteToken.slice(0, -2) + 'xx' }), /QUOTE_INVALID/);
  assert.equal(deals().length, 0, 'nothing was created by the refused attempts');
  const { id } = await store('buyListing', { listingId: 'l1', quantity: 2, quoteToken: q.quoteToken });
  const a = db.table('Agreement').get(id)!;
  assert.deepEqual([a.amount, a.deliveryFee, a.deliveryFeeState, a.deliveryMethod, a.status], [20000 + q.price, q.price, 'QUOTED', 'COURIER', 'AWAITING_FUNDING']);
  assert.equal(deals().length, 1);
});

test('shop: a price worked out before the listing’s weight changed is refused', async () => {
  const q = (await dlv('prequote', { listingId: 'l1', quantity: 1, dropoff })).quotes[0];
  db.seed('Listing', { ...db.table('Listing').get('l1')!, weightKg: 9 });
  await assert.rejects(store('buyListing', { listingId: 'l1', quantity: 1, quoteToken: q.quoteToken }), /QUOTE_EXPIRED/);
  assert.equal(deals().length, 0);
});

test('payment link: priced before the deal is made, and created with the price on it', async () => {
  const r = await dlv('prequote', { linkId: 'link', dropoff });
  assert.equal(r.itemNgn, 5000);
  const q = r.quotes[0];
  assert.deepEqual((({ k, id, weightKg }) => [k, id, weightKg])(verifyPrequote(KEY, q.quoteToken)), ['paymentLink', 'link', 2]);
  await assert.rejects(dlv('prequote', { linkId: 'link', dropoff }, 'seller'), /OWN_LINK/);
  await assert.rejects(grow('createAgreementFromLink', { linkId: 'link', quoteToken: expired(q.quoteToken) }), /QUOTE_EXPIRED/);
  assert.equal(deals().length, 0);
  const { id } = await grow('createAgreementFromLink', { linkId: 'link', quoteToken: q.quoteToken });
  const a = db.table('Agreement').get(id)!;
  assert.deepEqual([a.amount, a.deliveryFee, a.deliveryFeeState, a.paymentLinkId], [5000 + q.price, q.price, 'QUOTED', 'link']);
  // A shop price cannot be used on a link, and a link without courier refuses any price.
  const shopQuote = (await dlv('prequote', { listingId: 'l1', quantity: 1, dropoff })).quotes[0];
  await assert.rejects(grow('createAgreementFromLink', { linkId: 'link', quoteToken: shopQuote.quoteToken }), /QUOTE_INVALID/);
  db.seed('PaymentLink', { ...db.table('PaymentLink').get('link')!, deliveryEnabled: false });
  await assert.rejects(dlv('prequote', { linkId: 'link', dropoff }), /COURIER_NOT_SET_UP/);
});

const sendFunds = { initiatorRole: 'SENDER', amount: 8000, currency: 'NGN', disbursementType: 'ONE_TIME', category: 'physical_goods', description: 'Phone', expectedReleaseDate: '2030-01-01', recipientAccountNumber: 'PENDING', recipientBankCode: 'PENDING' };
const size = { weightKg: 2, dimensions: { length: 30, width: 20, height: 10 } };

test('Send funds: the buyer sees a courier price while creating the deal, from the seller’s saved pickup address', async () => {
  const r = await dlv('prequote', { recipientPhone: '+2348030000000', itemNgn: 8000, ...size, dropoff });
  const q = r.quotes[0];
  assert.ok(q.price > 0);
  const body = Buffer.from(String(q.quoteToken).split('.')[0], 'base64url').toString();
  assert.ok(!body.includes('Allen Avenue') && !body.includes('8012345678'), 'the seller’s address is never in what the buyer holds');
  const out = await create({ agreement: sendFunds, options: { invitedPhone: '+2348030000000', quoteToken: q.quoteToken } });
  const a = db.table('Agreement').get(out.id)!;
  assert.deepEqual([a.amount, a.deliveryFee, a.deliveryFeeState, a.deliveryParcelConfirmed, a.status], [8000 + q.price, q.price, 'QUOTED', false, 'AWAITING_RECIPIENT']);
  assert.equal(JSON.parse(a.deliveryParcel).weightKg, 2);
  assert.equal(JSON.parse(a.deliveryPickup).address, pickup.address);
  // The buyer chose this price themselves, so the deal goes to the seller already complete, and the address is kept
  // (sealed) for the buyer's next deal.
  assert.deepEqual([a.deliveryChoice, JSON.parse(a.deliveryQuote).chosenBy], ['COURIER', 'BUYER']);
  assert.equal(db.table('User').get('buyer')!.savedDropoff, a.deliveryDropoff);
});

test('Send funds: a seller whose account was frozen after the price was shown gets no deal', async () => {
  const q = (await dlv('prequote', { recipientPhone: '+2348030000000', itemNgn: 8000, ...size, dropoff })).quotes[0];
  db.seed('User', { ...db.table('User').get('seller')!, accountStatus: 'FROZEN' });
  const before = deals().length;
  await assert.rejects(create({ agreement: sendFunds, options: { invitedPhone: '+2348030000000', quoteToken: q.quoteToken } }), /QUOTE_EXPIRED/);
  assert.equal(deals().length, before);
});

test('Send funds: a price for another amount, another person or after the address is removed makes no deal', async () => {
  const q = (await dlv('prequote', { recipientPhone: '+2348030000000', itemNgn: 8000, ...size, dropoff })).quotes[0];
  const before = deals().length;
  await assert.rejects(create({ agreement: { ...sendFunds, amount: 9000 }, options: { invitedPhone: '+2348030000000', quoteToken: q.quoteToken } }), /QUOTE_INVALID/);
  await assert.rejects(create({ agreement: sendFunds, options: { invitedPhone: '+2348031111111', quoteToken: q.quoteToken } }), /QUOTE_EXPIRED/);
  await assert.rejects(create({ agreement: sendFunds, options: { quoteToken: q.quoteToken } }), /QUOTE_INVALID/);
  await assert.rejects(create({ agreement: { ...sendFunds, category: 'service_work' }, options: { invitedPhone: '+2348030000000', quoteToken: q.quoteToken } }), /COURIER_NOT_OFFERED/);
  db.seed('User', { ...db.table('User').get('seller')!, courierPickup: null });
  await assert.rejects(create({ agreement: sendFunds, options: { invitedPhone: '+2348030000000', quoteToken: q.quoteToken } }), /QUOTE_EXPIRED/);
  assert.equal(deals().length, before);
});

test('Send funds: with no saved address the buyer is told the price comes once the seller accepts, whoever the number is', async () => {
  db.seed('User', { ...db.table('User').get('seller')!, courierPickup: null });
  await assert.rejects(dlv('prequote', { recipientPhone: '+2348030000000', itemNgn: 8000, ...size, dropoff }), /COURIER_AFTER_ACCEPT/);
  await assert.rejects(dlv('prequote', { recipientPhone: '+2349999999999', itemNgn: 8000, ...size, dropoff }), /COURIER_AFTER_ACCEPT/);
});

async function sentWithCourier() {
  const q = (await dlv('prequote', { recipientPhone: '+2348030000000', itemNgn: 8000, ...size, dropoff })).quotes[0];
  const { id } = await create({ agreement: sendFunds, options: { invitedPhone: '+2348030000000', quoteToken: q.quoteToken } });
  return { id, q };
}
const accepted = (id: string, by = 'seller') => db.seed('Agreement', { ...db.table('Agreement').get(id)!, status: 'AWAITING_FUNDING', recipientId: by, participants: ['buyer', by] });

test('accepting: the seller confirms the parcel as described, or corrects it and the buyer’s price is worked out again', async () => {
  const { id, q } = await sentWithCourier();
  await courierOnAccept(db.table('Agreement').get(id)!, 'seller', { parcelConfirmed: true });
  assert.equal(db.table('Agreement').get(id)!.deliveryParcelConfirmed, true);
  accepted(id);
  // Unchanged parcel: nothing moves.
  assert.deepEqual(await dlv('confirmParcel', {}, 'seller', id), { confirmed: true, changed: false, deliveryFee: q.price });
  // The parcel is really 6 kg: same courier service, price worked out again, and the buyer is told.
  const r = await dlv('confirmParcel', { weightKg: 6, dimensions: { length: 40, width: 30, height: 20 } }, 'seller', id);
  const a = db.table('Agreement').get(id)!;
  assert.equal(r.changed, true);
  assert.deepEqual([a.deliveryFee, a.amount, a.deliveryFeeState, JSON.parse(a.deliveryParcel).weightKg], [r.deliveryFee, 8000 + r.deliveryFee, 'QUOTED', 6]);
  assert.equal(JSON.parse(a.deliveryQuote).changedBySeller, true);
  await assert.rejects(dlv('confirmParcel', { weightKg: 3 }, 'buyer', id), /NOT_FOUND/); // only the seller describes the parcel
});

test('accepting: once the buyer has started paying, the parcel can no longer change the price', async () => {
  const { id } = await sentWithCourier();
  accepted(id);
  db.seed('Transaction', { id: 't1', agreementId: id, status: 'PENDING', amount: 1 });
  await assert.rejects(dlv('confirmParcel', { weightKg: 6 }, 'seller', id), /PAYMENT_STARTED/);
});

test('accepting: if someone other than the priced seller accepts, the courier price comes off and the buyer is told', async () => {
  const { id } = await sentWithCourier();
  db.seed('User', { id: 'other', firstName: 'Other' });
  await courierOnAccept(db.table('Agreement').get(id)!, 'other', {});
  const a = db.table('Agreement').get(id)!;
  assert.deepEqual([a.amount, a.deliveryFee ?? null, a.deliveryFeeState ?? null, a.deliveryPickup ?? null], [8000, null, null, null]);
  assert.ok(db.rows('Activity').some((r: any) => r.userId === 'buyer' && /Choose delivery again/.test(r.title ?? r.heading ?? JSON.stringify(r))));
});

test('accepting: the seller can offer courier with a saved or a new pickup address in the same step', async () => {
  const { id } = await create({ agreement: sendFunds, options: { invitedPhone: '+2348030000000' } });
  await courierOnAccept(db.table('Agreement').get(id)!, 'seller', { courier: { useSaved: true, weightKg: 3 } });
  let a = db.table('Agreement').get(id)!;
  assert.deepEqual([JSON.parse(a.deliveryPickup).address, JSON.parse(a.deliveryParcel).weightKg, a.deliveryParcelConfirmed], [pickup.address, 3, true]);
  const fresh = { name: 'New place', address: '9 Awolowo Road, Ikoyi', state: 'Lagos', phone: '+2348011111111' };
  await courierOnAccept(db.table('Agreement').get(id)!, 'seller', { courier: { pickup: fresh, weightKg: 1 } });
  a = db.table('Agreement').get(id)!;
  assert.equal(JSON.parse(a.deliveryPickup).address, fresh.address);
  assert.equal(JSON.parse(db.table('User').get('seller')!.courierPickup).address, fresh.address, 'kept for their next deal');
  // The buyer can now price it and add it before paying.
  accepted(id);
  assert.ok((await dlv('prequote', { dropoff }, 'buyer', id)).quotes.length > 0);
});

test('a seller asking to be paid offers courier in the same step that creates the deal', async () => {
  const request = { ...sendFunds, initiatorRole: 'RECIPIENT', recipientAccountNumber: '0123456789', recipientBankCode: '044' };
  const out = await create({ agreement: request, options: { courier: { useSaved: true, weightKg: 2.5 } } }, 'seller');
  const a = db.table('Agreement').get(out.id)!;
  assert.deepEqual([JSON.parse(a.deliveryPickup).address, JSON.parse(a.deliveryParcel).weightKg, a.amount], [pickup.address, 2.5, 8000]);
  await assert.rejects(create({ agreement: request, options: { courier: { pickup: { name: 'x', address: 'Ikeja' }, weightKg: 2 } } }, 'seller'), /INVALID_PICKUP/);
  await assert.rejects(create({ agreement: { ...request, category: 'service_work' }, options: { courier: { useSaved: true, weightKg: 2 } } }, 'seller'), /COURIER_NOT_OFFERED/);
});

test('a seller reads, replaces and removes their own saved pickup address', async () => {
  assert.deepEqual(await dlv('myPickup', {}, 'seller'), { saved: true, address: pickup.address, name: pickup.name });
  assert.deepEqual(await dlv('myPickup', {}, 'buyer'), { saved: false, address: null, name: null });
  await assert.rejects(dlv('myPickup', { pickup: { name: 'x', address: 'Ikeja' } }, 'seller'), /INVALID_PICKUP/);
  assert.equal((await dlv('myPickup', { clear: true }, 'seller')).saved, false);
});
