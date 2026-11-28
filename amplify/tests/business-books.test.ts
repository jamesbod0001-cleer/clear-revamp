import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/growth-action/handler');
const call = async (sub: string, action: string, payload: Record<string, unknown>) => {
  const result = await handler({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } } as any, {} as any, () => {});
  return JSON.parse(result as string);
};
const month = '2025-10';
const expense = {
  requestId: '5768e46a-45d6-43fc-a060-1c2c994e2cbd',
  description: 'Packing tape',
  amountKobo: 125050,
  spentOn: '2025-10-02',
};

test('books keep confirmed seller payouts separate from owned, idempotent expense records', async () => {
  for (const id of ['seller', 'buyer']) db.seed('User', { id });
  db.seed('Agreement', { id: 'deal', senderId: 'buyer', recipientId: 'seller', description: 'Ankara fabric', shortCode: 'ABCD' });
  db.seed('Agreement', { id: 'ride', senderId: 'buyer', recipientId: 'seller', serviceKind: 'RIDER_DELIVERY' });
  const payout = { status: 'SUCCESSFUL', currency: 'NGN', participants: ['buyer', 'seller'], amount: 2500.75 };
  db.seed('Payout', { ...payout, id: 'paid', agreementId: 'deal', createdAt: '2025-09-29T00:00:00.000Z', settledAt: '2025-09-30T23:00:00.000Z' });
  db.seed('Payout', { ...payout, id: 'before', agreementId: 'deal', settledAt: '2025-09-30T22:59:59.999Z' });
  db.seed('Payout', { ...payout, id: 'after', agreementId: 'deal', settledAt: '2025-10-31T23:00:00.000Z' });
  db.seed('Payout', { ...payout, id: 'legacy', agreementId: 'deal', amount: 90, createdAt: '2025-10-05T00:00:00.000Z' });
  db.seed('Payout', { ...payout, id: 'inflight', agreementId: 'deal', status: 'PENDING', createdAt: '2025-10-05T00:00:00.000Z' });
  db.seed('Payout', { ...payout, id: 'delivery', agreementId: 'ride', createdAt: '2025-10-05T00:00:00.000Z' });

  await call('seller', 'saveBusinessExpense', expense);
  await call('seller', 'saveBusinessExpense', expense);
  await assert.rejects(call('seller', 'saveBusinessExpense', { ...expense, spentOn: '2025-10-32' }), /INVALID_EXPENSE/);

  const seller = await call('seller', 'businessBooks', { month });
  assert.equal(seller.moneyIn, 2590.75);
  assert.equal(seller.expenseTotal, 1250.50);
  assert.equal(seller.expenses.length, 1);
  assert.equal(seller.rows.length, 2);
  assert.equal(seller.hasEstimatedDates, true);
  assert.equal(seller.rows[1].title, 'Ankara fabric');
  assert.equal(seller.rows[1].dateEstimated, false);

  const buyer = await call('buyer', 'businessBooks', { month, ownerId: 'seller' });
  assert.equal(buyer.moneyIn, 0);
  assert.deepEqual(buyer.expenses, []);
  await assert.rejects(call('buyer', 'removeBusinessExpense', { id: seller.expenses[0].id }), /NOT_FOUND/);
  await call('seller', 'removeBusinessExpense', { id: seller.expenses[0].id });
  assert.equal((await call('seller', 'businessBooks', { month })).expenseTotal, 0);
});
