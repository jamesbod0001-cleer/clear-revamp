import { test } from 'node:test';
import assert from 'node:assert/strict';
import { previousMonthLagos, monthRange, buildStatement } from './statement';

// Run: npx tsx --test amplify/functions/shared/statement.test.ts
test('previous month uses Lagos time (UTC+1)', () => {
  assert.equal(previousMonthLagos(new Date('2026-11-01T06:00:00Z')), '2026-10');   // job time
  assert.equal(previousMonthLagos(new Date('2026-10-31T23:30:00Z')), '2026-10');   // already 1 Nov in Lagos
  assert.equal(previousMonthLagos(new Date('2026-10-31T22:30:00Z')), '2026-09');   // still 31 Oct in Lagos
  assert.equal(previousMonthLagos(new Date('2027-01-01T06:00:00Z')), '2026-12');   // year rollover
});

test('month range is a Lagos calendar month, [1st, next 1st)', () => {
  const r = monthRange('2026-12');
  assert.equal(r.from.toISOString(), '2026-11-30T23:00:00.000Z');
  assert.equal(r.to.toISOString(), '2026-12-31T23:00:00.000Z');
  assert.throws(() => monthRange('2026-1'));
});

const fakeClient = (tables: Record<string, any[]>, failing?: string) => ({
  // Every list or index query returns the whole table: the statement must keep only this person's rows itself.
  models: new Proxy({}, { get: (_t, name: string) => new Proxy({}, { get: (_m, op: string) => op === 'get'
    ? async ({ id }: { id: string }) => ({ data: (tables[name] ?? []).find(r => r.id === id) ?? null })
    : async () => name === failing ? { data: null, errors: [{ message: 'Validation error' }] } : { data: tables[name] ?? [], nextToken: null } }) }),
});

test('a statement lists what this person paid, was paid and was refunded, and nothing of the other side', async () => {
  const both = ['buyer', 'seller'];
  const tables = {
    Agreement: [
      { id: 'a1', senderId: 'buyer', recipientId: 'seller', amount: 10000, feeBearer: 'SENDER', description: 'Ankara fabric', shortCode: 'AAAA' },
      { id: 'a2', senderId: 'buyer', recipientId: 'seller', amount: 4000, feeBearer: 'RECIPIENT', description: 'Shoes', shortCode: 'BBBB' },
    ],
    Transaction: [
      { id: 't1', agreementId: 'a1', owner: 'buyer', status: 'SUCCESSFUL', amount: 10000, createdAt: '2026-11-10T09:00:00.000Z' },
      { id: 't2', agreementId: 'a2', owner: 'buyer', status: 'SUCCESSFUL', amount: 4000, createdAt: '2026-11-30T23:30:00.000Z' }, // 1 Dec in Lagos
      { id: 't3', agreementId: 'a1', owner: 'buyer', status: 'PENDING', amount: 10000, createdAt: '2026-11-09T09:00:00.000Z' },
      { id: 't4', agreementId: 'a1', owner: 'someone-else', status: 'SUCCESSFUL', amount: 99, createdAt: '2026-11-09T09:00:00.000Z' },
    ],
    Payout: [
      { id: 'p1', agreementId: 'a1', participants: both, status: 'SUCCESSFUL', amount: 10000, recipientAccountNumber: '0123456789', createdAt: '2026-11-12T09:00:00.000Z', settledAt: '2026-11-12T10:00:00.000Z' },
      { id: 'p2', agreementId: 'a1', participants: both, payeeId: 'helper', status: 'SUCCESSFUL', amount: 500, recipientAccountNumber: '1111111111', createdAt: '2026-11-12T09:00:00.000Z' },
    ],
    Refund: [{ id: 'r1', agreementId: 'a2', participants: both, status: 'SUCCESSFUL', amount: 4000, createdAt: '2026-12-02T09:00:00.000Z' }],
    ReferralWithdrawal: [],
  };
  const november = await buildStatement(fakeClient(tables), 'buyer', '2026-11');
  assert.deepEqual(november.rows.map(r => [r.title, r.note, r.amount, r.fee]), [['Paid through Cleer', 'Ankara fabric', -10000, 400]]);
  assert.equal(november.moneyOut, 10000);
  assert.equal(november.moneyIn, 0);
  assert.equal(november.fees, 400);

  const december = await buildStatement(fakeClient(tables), 'buyer', '2026-12');
  assert.deepEqual(december.rows.map(r => [r.title, r.amount]), [['Refund', 4000], ['Paid through Cleer', -4000]]);

  const seller = await buildStatement(fakeClient(tables), 'seller', '2026-11');
  assert.deepEqual(seller.rows.map(r => [r.title, r.note, r.amount]), [['Released to you', 'Ankara fabric · to your bank ••6789', 10000]]);
  assert.equal(seller.moneyIn, 10000);
  assert.equal(seller.moneyOut, 0);
});

test('a failed lookup is an error, never an empty statement', async () => {
  await assert.rejects(buildStatement(fakeClient({}, 'Payout'), 'buyer', '2026-11'), /List failed/);
});
