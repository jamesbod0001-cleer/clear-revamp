import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { refusePromoOnCreate, dropUnpaidWaiver, feeBackCredited } from './promo-use';
import { collectTotal, feeShares, waiverStands } from './level-perks';
import { RULES } from './rules';
const OFF = { ...RULES.proposals, firstDealsFree: { ...RULES.proposals.firstDealsFree, on: false } };

// Fee waivers are retired: Cleer never pays a deal's payment fee. These prove no path gives a new deal a zero fee,
// an old unpaid waived deal is charged the fee, and a deal already paid under a waiver keeps what was collected.

const setup = () => {
  const db = new FakeDb();
  // A promo row from before the change, still with a use left.
  db.seed('Promo', { id: 'FIRST_FREE-buyer', userId: 'buyer', kind: 'FIRST_FREE', maxAmount: 100000, usesLeft: 1, expiresAt: '2999-01-01T00:00:00.000Z' });
  const agreement = (id: string, extra = {}): any => db.seed('Agreement', { id, senderId: 'buyer', recipientId: 'seller', amount: 5000, feeBearer: 'SENDER', status: 'AWAITING_RECIPIENT', ...extra });
  // The real Amplify client throws the response when it carries errors; the shared fake returns it.
  const fake = db.client();
  const client = { ...fake, graphql: async (request: any) => {
    const response: any = await fake.graphql(request);
    if (response.errors?.length) throw { data: {}, errors: response.errors.map((e: any) => ({ ...e, errorType: `DynamoDB:${e.errorType}`, message: 'The conditional request failed' })) };
    return response;
  } };
  return { db, client, agreement };
};

test('a new deal never gets a waiver, even when the buyer holds an old promo and the app sends it', async () => {
  const { db, client, agreement } = setup();
  await refusePromoOnCreate(client, agreement('plain'));
  await refusePromoOnCreate(client, agreement('sent', { promoId: 'FIRST_FREE-buyer' }));
  for (const id of ['plain', 'sent']) {
    const a: any = db.table('Agreement').get(id)!;
    assert.ok(!a.feeWaived, id);
    assert.ok(!a.promoId, id);
    assert.equal(collectTotal(a), 5275, `${id}: the buyer pays the deal plus the Cleer fee`);
  }
  assert.equal(db.table('Promo').get('FIRST_FREE-buyer')!.usesLeft, 1, 'no promo use is spent');
});

test('with the free-deal offer off, the buyer total never drops the fee, whatever the waiver flag says', () => {
  for (const feeBearer of ['SENDER', 'SPLIT', 'RECIPIENT', null]) {
    const expected = 10000 + feeShares(10000, feeBearer).buyer;
    assert.equal(collectTotal({ amount: 10000, feeBearer, feeWaived: true }, OFF), expected, String(feeBearer));
    assert.equal(collectTotal({ amount: 10000, feeBearer, feeWaived: false }, OFF), expected, String(feeBearer));
  }
  assert.equal(collectTotal({ amount: 10000, feeBearer: 'SENDER', feeWaived: true }, OFF), 10400);
  // With the free first deal on, only the payment guard sets the waiver, and then it is honoured.
  assert.equal(collectTotal({ amount: 10000, feeBearer: 'SENDER', feeWaived: true }), 10000);
});

test('an unpaid deal still carrying an old waiver has it taken off before payment, in every unpaid state', async () => {
  const { db, client, agreement } = setup();
  for (const status of ['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING']) {
    const a = agreement(`u-${status}`, { status, feeWaived: true, promoId: 'FIRST_FREE-buyer' });
    assert.equal(waiverStands(a), false, `${status}: the app is shown the fee`);
    const after = await dropUnpaidWaiver(client, a);
    assert.equal(after.feeWaived, false);
    assert.equal(db.table('Agreement').get(a.id)!.feeWaived, false);
    assert.equal(collectTotal(after as any), 5275);
  }
});

test('a deal paid under a waiver keeps it, so nobody is charged after the fact', async () => {
  const { db, client, agreement } = setup();
  for (const status of ['FUNDED', 'IN_PROGRESS', 'RELEASED', 'CANCELLED']) {
    const a = agreement(`p-${status}`, { status, feeWaived: true, fundedAt: '2026-11-01T00:00:00.000Z' });
    assert.equal(waiverStands(a), true, status);
    assert.equal((await dropUnpaidWaiver(client, a)).feeWaived, true, status);
    assert.equal(db.table('Agreement').get(a.id)!.feeWaived, true, status);
  }
});

test('a deal that moved on while the waiver was being taken off is read again, not guessed', async () => {
  const { db, client, agreement } = setup();
  const stale = agreement('race', { status: 'AWAITING_RECIPIENT', feeWaived: true });
  // The seller accepted meanwhile: the stored row is AWAITING_FUNDING, the caller still holds AWAITING_RECIPIENT.
  db.seed('Agreement', { ...stale, status: 'AWAITING_FUNDING' });
  const after = await dropUnpaidWaiver(client, stale);
  assert.equal(after.feeWaived, false);
  assert.equal(db.table('Agreement').get('race')!.feeWaived, false);
  // Another attempt already took it off: nothing more to do.
  assert.equal((await dropUnpaidWaiver(client, stale)).feeWaived, false);
});

test('only an old fee-free deal can have had money credited back outside a refund', async () => {
  const { db, client } = setup();
  db.seed('CashbackCredit', { id: 'FEEBACK-old', userId: 'buyer', agreementId: 'old', amount: 1500, level: 'PROMO' });
  assert.equal(await feeBackCredited(client, { id: 'old', feeWaived: true }), 1500);
  assert.equal(await feeBackCredited(client, { id: 'old', feeWaived: false }), 0);
  assert.equal(await feeBackCredited(client, { id: 'none', feeWaived: true }), 0);
});
