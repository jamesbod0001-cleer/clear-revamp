import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { env } from '../test-support/stubs/env';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
env.BANK_CHECK_WEBHOOK_SECRET = 'test-bank-check-secret';
const { handler } = await import('../functions/bank-check-webhook/handler');

const call = (amount: number, id = 'credit-1') => handler({
  headers: { 'verif-hash': env.BANK_CHECK_WEBHOOK_SECRET },
  isBase64Encoded: false,
  body: JSON.stringify({
    id, amount, narration: 'CLR-ABCD',
    sender_account_name: 'Ada Okoro', sender_account_number: '0123456789',
    sender_bank_code: '058', sender_bank_name: 'GTBank',
  }),
} as any, {} as any, () => {});

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'ada', nameLocked: true, legalFirstName: 'Ada', legalLastName: 'Okoro' });
  db.seed('BankCheck', { id: 'check', reference: 'CLR-ABCD', userId: 'ada', status: 'PENDING', expiresAt: new Date(Date.now() + 86400000).toISOString() });
});

test('only ₦50 from the matching account can verify a bank', async (t) => {
  const refunds: { amount: number; key: string }[] = [];
  t.mock.method(globalThis, 'fetch', async (url: string, init?: RequestInit) => {
    if (url.includes('/token')) return Response.json({ access_token: 'test' });
    const transfer = JSON.parse(String(init?.body));
    refunds.push({
      amount: transfer.payment_instruction.amount.value,
      key: new Headers(init?.headers).get('X-Idempotency-Key') ?? '',
    });
    return Response.json({ status: 'success' });
  });

  for (const amount of [49, 51]) {
    assert.deepEqual(await call(amount, `credit-${amount}`), { statusCode: 200, body: 'refund submitted' });
    assert.equal(db.rows('PayoutDestination').length, 0);
    assert.equal(db.rows('BankCheck')[0].status, 'PENDING');
  }
  assert.deepEqual(refunds, [
    { amount: 49, key: 'CLRV-REF-credit-49' },
    { amount: 51, key: 'CLRV-REF-credit-51' },
  ]);

  assert.deepEqual(await call(50), { statusCode: 200, body: 'ok' });
  assert.equal(db.rows('PayoutDestination').length, 1);
  assert.equal(db.rows('BankCheck')[0].status, 'MATCHED');
  assert.deepEqual(await call(50), { statusCode: 200, body: 'already processed' });
  assert.equal(refunds.length, 3);
});

test('a failed refund leaves the bank check pending', async (t) => {
  t.mock.method(globalThis, 'fetch', async (url: string) =>
    url.includes('/token') ? Response.json({ access_token: 'test' }) : new Response('', { status: 503 }));
  assert.deepEqual(await call(51), { statusCode: 502, body: 'refund unavailable' });
  assert.equal(db.rows('PayoutDestination').length, 0);
  assert.equal(db.rows('BankCheck')[0].status, 'PENDING');
});
