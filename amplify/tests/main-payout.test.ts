import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// A seller with more than one bank chooses which one their link, shop and pay-code sales are paid into.
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: clientWrite } = await import('../functions/client-write/handler');
const { mainPayoutOf, sellerPayoutDestination } = await import('../functions/shared/seller-checkout');

const write = async (action: string, input: any, sub = 'seller') =>
  JSON.parse(await clientWrite({ identity: { sub }, arguments: { action, input: JSON.stringify(input) } } as any) as string);

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'seller', firstName: 'Ada', lastName: 'Okafor', kycTier: 'NIN', accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'other', firstName: 'Bola', lastName: 'Bello', kycTier: 'NIN', accountStatus: 'ACTIVE' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '044', userId: 'seller', accountName: 'Ada Okafor', createdAt: '2026-01-01T00:00:00Z' });
  db.seed('PayoutDestination', { accountNumber: '2222222222', bankCode: '057', userId: 'seller', accountName: 'Ada Okafor', createdAt: '2026-06-01T00:00:00Z' });
  db.seed('PayoutDestination', { accountNumber: '0987654321', bankCode: '058', userId: 'seller', accountName: 'Grace Bello', createdAt: '2026-03-01T00:00:00Z' });
  db.seed('PayoutDestination', { accountNumber: '5555555555', bankCode: '033', userId: 'other', accountName: 'Bola Bello', createdAt: '2026-09-01T00:00:00Z' });
});

test('with no choice made, the newest account is the main one', async () => {
  assert.deepEqual(await write('mainPayoutAccount', {}), { accountNumber: '2222222222', bankCode: '057' });
});

test('the seller chooses an older account, and link and shop sales are paid there', async () => {
  const out = await write('setMainPayoutAccount', { accountNumber: '0123456789', bankCode: '044' });
  assert.equal(out.ok, true);
  assert.deepEqual(await write('mainPayoutAccount', {}), { accountNumber: '0123456789', bankCode: '044' });
  assert.equal((await sellerPayoutDestination(db.client(), 'seller'))!.accountNumber, '0123456789');
});

test('a bank added after the choice does not quietly take over', () => {
  const rows = [
    { id: 'chosen', mainSince: '2026-02-01T00:00:00Z', createdAt: '2026-01-01T00:00:00Z' },
    { id: 'added-later', mainSince: null, createdAt: '2026-11-01T00:00:00Z' },
  ];
  assert.equal(mainPayoutOf(rows)!.id, 'chosen');
  // The latest choice wins over an earlier one.
  assert.equal(mainPayoutOf([...rows, { id: 'chosen-later', mainSince: '2026-12-01T00:00:00Z', createdAt: '2025-01-01T00:00:00Z' }])!.id, 'chosen-later');
  assert.equal(mainPayoutOf([]), null);
});

test('only the seller’s own account, in their verified name, can be made main', async () => {
  await assert.rejects(write('setMainPayoutAccount', { accountNumber: '5555555555', bankCode: '033' }), /PAYOUT_NOT_YOURS/);
  await assert.rejects(write('setMainPayoutAccount', { accountNumber: '0987654321', bankCode: '058' }), /PAYOUT_NAME_MISMATCH/);
  await assert.rejects(write('setMainPayoutAccount', { accountNumber: '1111111111', bankCode: '999' }), /PAYOUT_NOT_YOURS/);
  assert.deepEqual(await write('mainPayoutAccount', {}), { accountNumber: '2222222222', bankCode: '057' });
});

test('someone with no bank has no main bank', async () => {
  db.seed('User', { id: 'new', firstName: 'Chi', lastName: 'Eze', kycTier: 'PHONE', accountStatus: 'ACTIVE' });
  assert.deepEqual(await write('mainPayoutAccount', {}, 'new'), {});
});
