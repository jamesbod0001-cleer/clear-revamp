import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

// At the door: "What arrived?" (accept some of the items) and refusing the parcel with a reason.
// Money rules (owner, Dec 2026): a part accept pays the seller the accepted items plus delivery and sends the missing
// items' price back to the buyer through the dispute-split refund; a refusal the buyer chose keeps the delivery fee out
// of their refund; a refusal blaming the seller holds the money for a dispute.

process.env.PAYOUT_SEND_COST_NGN = '0';
process.env.REFUND_SEND_COST_NGN = '0';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: delivery } = await import('../functions/delivery-action/handler');
const { handler: payouts } = await import('../functions/process-payouts/handler');
const { refusalFor, allowedActions } = await import('../functions/shared/delivery-rules');
const door = await import('../functions/shared/door-outcome');
const { partialSplit, partialAcceptOffer, doorSplitOf, doorItemShare, acceptPart, partStatusReason, lateEnough } = door;

const ID = 'door0001-aaaa', REF = 'door-ref';
const past = new Date(Date.now() - 60_000).toISOString();
const silently = async <T>(f: () => Promise<T>) => { const log = console.log; console.log = () => {}; try { return await f(); } finally { console.log = log; } };

function seedDeal(over: Record<string, unknown> = {}) {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Bisi', lastName: 'Buyer', phoneNumber: '+2348000000001' });
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Person', accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'rider-1', firstName: 'Musa', ninVerifiedAt: '2026-12-01T00:00:00Z' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', accountName: 'Seller Person', userId: 'seller', currency: 'NGN' });
  db.seed('Shipment', { id: 's1', agreementId: ID, method: 'RIDER', kind: 'RIDER', status: 'OUT_FOR_DELIVERY', riderName: 'Musa', riderPhone: '+2348031234567', riderUserId: 'rider-1', participants: ['buyer', 'seller'], createdAt: past });
  return db.seed('Agreement', {
    id: ID, shortCode: 'CLR-DOOR', amount: 20000, currency: 'NGN', category: 'physical_goods', disbursementType: 'ONE_TIME', status: 'IN_PROGRESS',
    senderId: 'buyer', recipientId: 'seller', initiatorRole: 'SENDER', initiatorId: 'buyer', participants: ['buyer', 'seller'], description: 'Ankara gown',
    recipientAccountNumber: '0123456789', recipientBankCode: '058', storefrontListingId: 'gown', storefrontQuantity: 2, activeShipmentId: 's1', ...over,
  });
}
const deal = () => db.table('Agreement').get(ID)!;
const call = (action: string, payload: any = {}, sub = 'buyer') =>
  Promise.resolve(delivery({ identity: { sub }, arguments: { agreementId: ID, action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));

const deps = (over: Partial<Parameters<typeof acceptPart>[3]> = {}) => {
  const told: string[] = [];
  return { told, deps: {
    approve: async () => {}, releaseAt: async () => new Date(Date.now() + 2 * 3_600_000).toISOString(),
    refusal: (a: any, s: any) => refusalFor({ action: 'acceptPart', role: 'BUYER', actor: 'buyer', agreement: a, shipment: s }),
    moveShipment: async (s: any) => { db.seed('Shipment', { ...db.table('Shipment').get(s.id), status: 'CONFIRMED' }); },
    event: async () => {}, tell: async (u: string, h: string, b: string) => { told.push(`${u}|${h}|${b}`); },
    naira: (n: number) => `₦${n.toLocaleString('en-NG', { minimumFractionDigits: 0, maximumFractionDigits: 2 })}`, ...over,
  } };
};

beforeEach(() => { db.tables.clear(); });

// ---------- maths ----------

test('the split is kobo-exact: the two parts always add up to the item price, the buyer’s part rounded down', () => {
  assert.deepEqual(partialSplit(2_000_000, 2, 1), { sellerKobo: 1_000_000, refundKobo: 1_000_000 });
  assert.deepEqual(partialSplit(1_000_001, 3, 1), { sellerKobo: 333_334, refundKobo: 666_667 });
  assert.deepEqual(partialSplit(1_000_000, 3, 2), { sellerKobo: 666_667, refundKobo: 333_333 });
  for (let units = 2; units <= 12; units++) for (let accepted = 1; accepted < units; accepted++) for (const item of [100_00, 99_999, 1_234_567, 7]) {
    if (item < units) continue;
    const { sellerKobo, refundKobo } = partialSplit(item, units, accepted);
    assert.equal(sellerKobo + refundKobo, item);
    assert.ok(Number.isInteger(sellerKobo) && Number.isInteger(refundKobo));
    assert.ok(Math.abs(refundKobo - item * (units - accepted) / units) < 1);
  }
  for (const bad of [[100, 2, 0], [100, 2, 2], [100, 1, 1], [100, 3, 1.5], [-1, 2, 1], [10.5, 2, 1]] as [number, number, number][]) assert.throws(() => partialSplit(bad[0], bad[1], bad[2]));
  assert.equal(doorItemShare(20000, partStatusReason(1, 2)), 10000);
  assert.equal(doorItemShare(10000.01, 'SPLIT:ITEMS:1/3'), 3333.34);
  assert.equal(doorItemShare(20000, 'SPLIT:REFUSED:CHANGED_MIND'), 0);
});

test('only a part accept or a refusal is read back; a dispute split, a seller-fault reason or nonsense is not', () => {
  assert.deepEqual(doorSplitOf('SPLIT:ITEMS:1/2'), { kind: 'ITEMS', accepted: 1, units: 2 });
  assert.deepEqual(doorSplitOf('SPLIT:REFUSED:NOT_HOME'), { kind: 'REFUSED', reason: 'NOT_HOME' });
  for (const s of ['SPLIT:50', 'SPLIT:ITEMS:2/2', 'SPLIT:ITEMS:0/2', 'SPLIT:REFUSED:DAMAGED', 'CANCEL:BUYER_REFUSED', null, '']) assert.equal(doorSplitOf(s), null, String(s));
});

test('the option exists only for an order with an item list of 2 or more', () => {
  const base = { disbursementType: 'ONE_TIME', currency: 'NGN', amount: 20000, storefrontListingId: 'gown', storefrontQuantity: 2, description: 'Ankara gown' };
  assert.deepEqual(partialAcceptOffer(base), { units: 2, itemKobo: 2_000_000, deliveryKobo: 0 });
  assert.deepEqual(partialAcceptOffer({ ...base, amount: 22500, deliveryFee: 2500 }), { units: 2, itemKobo: 2_000_000, deliveryKobo: 250_000 });
  for (const over of [{ storefrontQuantity: 1 }, { storefrontListingId: null }, { disbursementType: 'MILESTONES' }, { collaboratorPayoutPlan: '[]' },
    { description: 'Plumbing · includes ₦5,000 call-out' }, { serviceKind: 'RIDER_DELIVERY' }, { bookingStartsAt: past }, { currency: 'USD' }]) {
    assert.equal(partialAcceptOffer({ ...base, ...over }), null, JSON.stringify(over));
  }
  assert.equal(partialAcceptOffer({ ...base, description: 'Plain deal', storefrontListingId: undefined }), null, 'a typed deal has no item list');
});

test('“late” is only the seller’s fault more than 24 hours after the promised time', () => {
  const now = Date.parse('2026-12-21T12:00:00Z');
  assert.equal(lateEnough('2026-12-20T11:59:00Z', now), true);
  assert.equal(lateEnough('2026-12-20T12:30:00Z', now), false);
  assert.equal(lateEnough(null, now), false);
});

// ---------- part accept: the write ----------

test('accepting 1 of 2 moves the deal to a split release once, with the seller told the split before payout', async () => {
  seedDeal();
  const { deps: d, told } = deps();
  const out = await acceptPart(db.client(), 'buyer', { agreementId: ID, accepted: 1 }, d);
  assert.deepEqual([out.sellerItems, out.refund, out.units, out.accepted], [10000, 10000, 2, 1]);
  assert.equal(deal().status, 'PROCESSING_RELEASE');
  assert.equal(deal().statusReason, 'SPLIT:ITEMS:1/2');
  assert.ok(Date.parse(deal().releaseEligibleAt) > Date.now() + 3_600_000, 'the payout waits the release pause');
  assert.equal(db.table('Shipment').get('s1')!.status, 'CONFIRMED');
  assert.ok(told.some(t => t.startsWith('seller|') && t.includes('1 of 2') && t.includes('₦10,000')));
  // The same tap again (a retry after a lost answer) gives the same answer and changes nothing.
  const again = await acceptPart(db.client(), 'buyer', { agreementId: ID, accepted: 1 }, d);
  assert.equal((again as { repeated?: boolean }).repeated, true);
  // A different count after the decision is refused.
  await assert.rejects(acceptPart(db.client(), 'buyer', { agreementId: ID, accepted: 2 }, d), /TOO_LATE|INVALID/);
});

test('a double tap sends one decision: the second returns the first answer', async () => {
  seedDeal({ storefrontQuantity: 3, amount: 30000 });
  const { deps: d } = deps();
  const results = await Promise.allSettled([1, 1].map(() => acceptPart(db.client(), 'buyer', { agreementId: ID, accepted: 1 }, d)));
  assert.ok(results.every(r => r.status === 'fulfilled'), JSON.stringify(results));
  assert.equal(deal().statusReason, 'SPLIT:ITEMS:1/3');
});

test('two different counts at once: one wins, the other is refused, never both', async () => {
  seedDeal({ storefrontQuantity: 3, amount: 30000 });
  const { deps: d } = deps();
  const results = await Promise.allSettled([1, 2].map(n => acceptPart(db.client(), 'buyer', { agreementId: ID, accepted: n }, d)));
  assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
  assert.match(deal().statusReason, /^SPLIT:ITEMS:[12]\/3$/);
});

test('a dispute or cancel that lands while the buyer confirms wins; nothing is split', async () => {
  for (const race of [{ status: 'DISPUTED', activeDisputeId: 'd1' }, { activeDisputeId: 'd1', pendingDispute: '{}' }, { cancelRequestStatus: 'PENDING' }, { status: 'CANCELLED' }]) {
    seedDeal();
    const { deps: d } = deps({ approve: async () => { db.seed('Agreement', { ...deal(), ...race }); } });
    await assert.rejects(acceptPart(db.client(), 'buyer', { agreementId: ID, accepted: 1 }, d), /CHANGED/, JSON.stringify(race));
    assert.notEqual(deal().statusReason, 'SPLIT:ITEMS:1/2');
    assert.notEqual(db.table('Shipment').get('s1')!.status, 'CONFIRMED');
  }
});

test('refused once a dispute is open, after release, without an item list, for the seller, or with a wrong PIN', async () => {
  const { deps: d } = deps();
  seedDeal({ status: 'DISPUTED', activeDisputeId: 'd1' });
  await assert.rejects(acceptPart(db.client(), 'buyer', { agreementId: ID, accepted: 1 }, d), /DISPUTED/);
  seedDeal({ activeDisputeId: 'd1' });
  await assert.rejects(acceptPart(db.client(), 'buyer', { agreementId: ID, accepted: 1 }, d), /DISPUTED/);
  for (const status of ['PROCESSING_RELEASE', 'RELEASED']) {
    seedDeal({ status });
    await assert.rejects(acceptPart(db.client(), 'buyer', { agreementId: ID, accepted: 1 }, d), /TOO_LATE/, status);
  }
  seedDeal({ storefrontQuantity: 1 });
  await assert.rejects(acceptPart(db.client(), 'buyer', { agreementId: ID, accepted: 1 }, d), /PART_ACCEPT_UNAVAILABLE/);
  seedDeal();
  await assert.rejects(acceptPart(db.client(), 'seller', { agreementId: ID, accepted: 1 }, d), /FORBIDDEN/);
  for (const n of [0, 2, 1.5, 'x']) await assert.rejects(acceptPart(db.client(), 'buyer', { agreementId: ID, accepted: n }, d), /INVALID_REQUEST/);
  const { deps: wrongPin } = deps({ approve: async () => { throw new Error('PIN_WRONG|Wrong PIN'); } });
  await assert.rejects(acceptPart(db.client(), 'buyer', { agreementId: ID, accepted: 1 }, wrongPin), /PIN_WRONG/);
  assert.equal(deal().status, 'IN_PROGRESS');
  // The delivery must still be open (a confirmed delivery has nothing to accept).
  db.seed('Shipment', { ...db.table('Shipment').get('s1'), status: 'CONFIRMED' });
  await assert.rejects(acceptPart(db.client(), 'buyer', { agreementId: ID, accepted: 1 }, d), /NO_SHIPMENT/);
});

test('the delivery screen is told the item list and offers the step only to the buyer', async () => {
  seedDeal({ amount: 22500, deliveryFee: 2500, deliveryFeeState: 'SPENT' });
  const got = await call('get');
  assert.deepEqual(got.partOffer, { units: 2, itemTotal: 20000, deliveryFee: 2500 });
  assert.equal(got.riderVerified, true);
  assert.ok(got.actions.includes('acceptPart') && got.actions.includes('refuseParcel'));
  const seller = await call('get', {}, 'seller');
  assert.ok(!seller.actions.includes('acceptPart') && !seller.actions.includes('refuseParcel'));
  db.seed('User', { id: 'rider-1', firstName: 'Musa' });
  assert.equal((await call('get')).riderVerified, false, 'no identity check, no “verified”');
  assert.ok(!allowedActions({ role: 'BUYER', actor: 'buyer', agreement: { ...deal(), status: 'DISPUTED' }, shipment: db.table('Shipment').get('s1') }).includes('acceptPart'));
});

// ---------- part accept: the payout ----------

function seedForPayout(over: Record<string, unknown>, paid: number) {
  seedDeal({ status: 'PROCESSING_RELEASE', releaseEligibleAt: past, ...over });
  db.seed('Transaction', { id: 't1', agreementId: ID, reference: REF, flutterwaveId: 'chg_1', status: 'SUCCESSFUL', amount: paid, gatewayFee: 0, owner: 'buyer' });
  return installFlutterwave({ charges: { chg_1: { id: 'chg_1', status: 'succeeded', amount: paid, currency: 'NGN', reference: REF, meta: { cleer_agreement_id: ID } } } });
}
const sent = (flw: any) => flw.transfers.reduce((s: number, t: any) => s + t.payment_instruction.amount.value, 0);
const refunded = (flw: any) => flw.refunds.reduce((s: number, r: any) => s + r.amount, 0);

test('payout of 1 of 2: the seller gets one item, the buyer gets the other back, once, through the split refund', async () => {
  const flw = seedForPayout({ statusReason: 'SPLIT:ITEMS:1/2' }, 20000);
  await silently(() => payouts({})); await silently(() => payouts({}));
  assert.equal(sent(flw), 10000);
  assert.equal(refunded(flw), 10000);
  assert.equal(flw.transfers.length, 1); assert.equal(flw.refunds.length, 1);
  assert.ok(db.rows('Refund')[0].id.startsWith(`REF-${ID}-SPLIT`));
  assert.match(db.rows('Refund')[0].reason, /did not arrive \(1 of 2\)/);
});

test('the seller keeps the whole delivery fee: their own rider’s fee is paid with the items; a courier’s stays with the courier', async () => {
  // The seller's own rider (SELLER_SHIPS): items + delivery to the seller.
  let flw = seedForPayout({ statusReason: 'SPLIT:ITEMS:2/3', storefrontQuantity: 3, amount: 32000, deliveryFee: 2000, deliveryFeeState: 'SELLER_SHIPS' }, 32000);
  await silently(() => payouts({}));
  assert.equal(sent(flw), 20000 + 2000);
  assert.equal(refunded(flw), 10000);
  // A rider paid from the held delivery money (SPENT): nothing of it comes back to the buyer.
  flw = seedForPayout({ statusReason: 'SPLIT:ITEMS:1/2', amount: 22500, deliveryFee: 2500, deliveryFeeState: 'SPENT' }, 22500);
  await silently(() => payouts({}));
  assert.equal(sent(flw), 10000);
  assert.equal(refunded(flw), 10000);
});

test('the Cleer fee follows the dispute split: a seller who carries it pays it on the whole deal, from their share', async () => {
  const { feeShares } = await import('../functions/shared/level-perks');
  const fee = feeShares(20000, 'RECIPIENT', false).seller;
  const flw = seedForPayout({ statusReason: 'SPLIT:ITEMS:1/2', feeBearer: 'RECIPIENT' }, 20000);
  await silently(() => payouts({}));
  assert.equal(Math.round(sent(flw) * 100), Math.round((10000 - fee) * 100));
  assert.equal(refunded(flw), 10000);
});

// ---------- refusing the parcel ----------

test('a refusal blaming the seller holds the money for a dispute; nothing is refunded on the buyer’s word', async () => {
  seedDeal();
  const out = await silently(() => call('refuseParcel', { reason: 'DAMAGED' }));
  assert.equal(out.next, 'DISPUTE');
  assert.equal(deal().autoReleaseBlocked, true);
  assert.equal(deal().autoReleaseBlockReason, 'REFUSED:DAMAGED');
  assert.equal(deal().status, 'IN_PROGRESS', 'no refund, no cancel');
  assert.equal(db.table('Shipment').get('s1')!.status, 'RETURNING');
  await assert.rejects(call('refuseParcel', { reason: 'DAMAGED' }), /WRONG_STATUS/, 'once is enough');
});

test('“late” is refused before 24 hours past the promised time', async () => {
  seedDeal({ deliverBy: new Date(Date.now() - 3_600_000).toISOString() });
  await assert.rejects(call('refuseParcel', { reason: 'LATE' }), /NOT_LATE/);
  seedDeal({ deliverBy: new Date(Date.now() - 25 * 3_600_000).toISOString() });
  assert.equal((await silently(() => call('refuseParcel', { reason: 'LATE' }))).next, 'DISPUTE');
});

test('the buyer’s own choice: an ordinary refund with the delivery already paid for kept out', async () => {
  seedDeal({ amount: 22500, deliveryFee: 2500, deliveryFeeState: 'SPENT' });
  const out = await silently(() => call('refuseParcel', { reason: 'CHANGED_MIND' }));
  assert.equal(out.next, 'REFUND');
  assert.equal(deal().status, 'CANCELLED');
  assert.equal(deal().cancelReason, 'BUYER_REFUSED');
  const { refundBreakdown, deliverySpentOf } = await import('../functions/shared/rules');
  const b = refundBreakdown({ paid: 22500, gatewayFee: 0, reason: 'BUYER_REFUSED', deliverySpent: deliverySpentOf(deal()) });
  assert.equal(b.refund, 20000);
  assert.equal(b.deliveryKept, 2500);
});

test('the buyer’s own choice when the seller carried it: the seller is paid the delivery fee, the item price goes back', async () => {
  seedDeal({ amount: 22000, deliveryFee: 2000, deliveryFeeState: 'SELLER_SHIPS' });
  const out = await silently(() => call('refuseParcel', { reason: 'NOT_HOME' }));
  assert.equal(out.next, 'SETTLE');
  assert.equal(deal().status, 'PROCESSING_RELEASE');
  assert.equal(deal().statusReason, 'SPLIT:REFUSED:NOT_HOME');
  db.seed('Agreement', { ...deal(), releaseEligibleAt: past });
  db.seed('Transaction', { id: 't1', agreementId: ID, reference: REF, flutterwaveId: 'chg_1', status: 'SUCCESSFUL', amount: 22000, gatewayFee: 0, owner: 'buyer' });
  const flw = installFlutterwave({ charges: { chg_1: { id: 'chg_1', status: 'succeeded', amount: 22000, currency: 'NGN', reference: REF, meta: { cleer_agreement_id: ID } } } });
  await silently(() => payouts({}));
  assert.equal(sent(flw), 2000);
  assert.equal(refunded(flw), 20000);
});

test('refusing needs a known reason, is for the buyer only, and only while the rider has it', async () => {
  seedDeal();
  await assert.rejects(call('refuseParcel', { reason: 'BECAUSE' }), /INVALID_REQUEST/);
  await assert.rejects(call('refuseParcel', { reason: 'CHANGED_MIND' }, 'seller'), /FORBIDDEN/);
  db.seed('Shipment', { ...db.table('Shipment').get('s1'), status: 'BOOKED' });
  await assert.rejects(call('refuseParcel', { reason: 'CHANGED_MIND' }), /WRONG_STATUS/);
  seedDeal({ status: 'DISPUTED', activeDisputeId: 'd1' });
  await assert.rejects(call('refuseParcel', { reason: 'CHANGED_MIND' }), /DISPUTED/);
});
