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
  // Every return is the credit less the ₦10 bank transfer charge: Cleer never pays to send it back.
  assert.deepEqual(refunds, [
    { amount: 39, key: 'CLRV-REF-credit-49' },
    { amount: 41, key: 'CLRV-REF-credit-51' },
  ]);

  assert.deepEqual(await call(50), { statusCode: 200, body: 'ok' });
  assert.equal(db.rows('PayoutDestination').length, 1);
  assert.equal(db.rows('BankCheck')[0].status, 'MATCHED');
  assert.deepEqual(await call(50), { statusCode: 200, body: 'already processed' });
  assert.equal(refunds.length, 3);
  assert.deepEqual(refunds[2], { amount: 40, key: 'CLRV-REF-credit-1' });
  assert.equal(db.rows('Activity')[0].supportingText, 'GTBank ••6789 is now your payout bank. ₦40 is on its way back to your bank account: the ₦50 you sent less the ₦10 bank transfer charge.');
});

const transfers = (t: any) => {
  const sent: number[] = [];
  t.mock.method(globalThis, 'fetch', async (url: string, init?: RequestInit) => {
    if (url.includes('/token')) return Response.json({ access_token: 'test' });
    sent.push(JSON.parse(String(init?.body)).payment_instruction.amount.value);
    return Response.json({ status: 'success' });
  });
  return sent;
};

test('a name that does not match gets the ₦50 back less the bank transfer charge, and is told so', async (t) => {
  const sent = transfers(t);
  db.seed('User', { id: 'ada', nameLocked: true, legalFirstName: 'Completely', legalLastName: 'Different' });
  assert.deepEqual(await call(50), { statusCode: 200, body: 'ok' });
  assert.deepEqual(sent, [40]);
  assert.equal(db.rows('BankCheck')[0].status, 'MISMATCH');
  assert.equal(db.rows('Activity')[0].supportingText, '₦40 is on its way back to your bank account: the ₦50 you sent less the ₦10 bank transfer charge. Send it from a Nigerian account in your own name.');
});

test('when the bank transfer charge is ₦50 or more nothing is sent back and the check still completes', async (t) => {
  const sent = transfers(t);
  process.env.PAYOUT_SEND_COST_NGN = '50';
  try {
    assert.deepEqual(await call(50), { statusCode: 200, body: 'ok' });
    assert.deepEqual(sent, [], 'no transfer is made');
    assert.equal(db.rows('BankCheck')[0].status, 'MATCHED');
    assert.equal(db.rows('PayoutDestination').length, 1);
    assert.equal(db.rows('Activity')[0].supportingText, 'GTBank ••6789 is now your payout bank. The bank check is complete. The ₦50 you sent covered the bank transfer charge, so nothing is sent back.');
    assert.deepEqual(await call(50), { statusCode: 200, body: 'already processed' });
    assert.deepEqual(sent, []);
  } finally { delete process.env.PAYOUT_SEND_COST_NGN; }
});

test('a return the bank refuses leaves the ₦50 check pending, so a repeat can finish it', async (t) => {
  t.mock.method(globalThis, 'fetch', async (url: string) =>
    url.includes('/token') ? Response.json({ access_token: 'test' }) : new Response('', { status: 503 }));
  assert.deepEqual(await call(50), { statusCode: 502, body: 'refund unavailable' });
  assert.equal(db.rows('BankCheck')[0].status, 'PENDING');
  assert.equal(db.rows('PayoutDestination').length, 0);
  assert.equal(db.rows('Activity').length, 0);
});

test('a failed refund leaves the bank check pending', async (t) => {
  t.mock.method(globalThis, 'fetch', async (url: string) =>
    url.includes('/token') ? Response.json({ access_token: 'test' }) : new Response('', { status: 503 }));
  assert.deepEqual(await call(51), { statusCode: 502, body: 'refund unavailable' });
  assert.equal(db.rows('PayoutDestination').length, 0);
  assert.equal(db.rows('BankCheck')[0].status, 'PENDING');
});

const refundsOk = (t: any) => t.mock.method(globalThis, 'fetch', async (url: string) =>
  url.includes('/token') ? Response.json({ access_token: 'test' }) : Response.json({ status: 'success' }));

test('an account another Cleer user holds is refused, not announced as the payout bank', async (t) => {
  refundsOk(t);
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', userId: 'someone-else', accountName: 'Ada Okoro', bankName: 'GTBank', currency: 'NGN' });
  assert.deepEqual(await call(50), { statusCode: 200, body: 'ok' });
  const check = db.rows('BankCheck')[0];
  assert.equal(check.status, 'MISMATCH');
  assert.equal(check.payoutDestinationId, undefined);
  assert.equal(db.rows('PayoutDestination')[0].userId, 'someone-else');
  assert.equal(db.rows('User')[0].firstPayoutHoldUntil, undefined);
  const notes = db.rows('Activity').map(a => `${a.title} ${a.body ?? a.message ?? ''}`).join(' ');
  assert.doesNotMatch(notes, /is now your payout bank/);
});

test('an account the seller already saved is reused', async (t) => {
  refundsOk(t);
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', userId: 'ada', accountName: 'Ada Okoro', bankName: 'GTBank', currency: 'NGN' });
  assert.deepEqual(await call(50), { statusCode: 200, body: 'ok' });
  assert.equal(db.rows('BankCheck')[0].status, 'MATCHED');
  assert.equal(db.rows('BankCheck')[0].payoutDestinationId, '0123456789:058');
  assert.equal(db.rows('PayoutDestination').length, 1);
});

test('a payout bank that cannot be saved leaves the check pending', async (t) => {
  refundsOk(t);
  const model = db.model.bind(db);
  t.mock.method(db, 'model', (name: string) => name === 'PayoutDestination'
    ? { ...model(name), get: async () => ({ data: null }), create: async () => ({ data: null, errors: [{ message: 'down' }] }) }
    : model(name));
  assert.equal((await call(50) as any).statusCode, 503);
  assert.equal(db.rows('BankCheck')[0].status, 'PENDING');
  assert.equal(db.rows('Activity').length, 0);
});

test('the app is told when a check was refused because the account is in use', async (t) => {
  refundsOk(t);
  const { v6Action } = await import('../functions/growth-action/v6-actions');
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', userId: 'someone-else', accountName: 'Ada Okoro', bankName: 'GTBank', currency: 'NGN' });
  await call(50);
  const inUse: any = await v6Action(db.client(), { id: 'ada' }, 'ada', 'bankCheckStatus', { id: 'check' });
  assert.equal(inUse.status, 'MISMATCH');
  assert.equal(inUse.reason, 'ACCOUNT_IN_USE');

  db.seed('BankCheck', { ...db.rows('BankCheck')[0], nameScore: 0.2 });
  const wrongName: any = await v6Action(db.client(), { id: 'ada' }, 'ada', 'bankCheckStatus', { id: 'check' });
  assert.equal(wrongName.reason, undefined);
});
