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
  // Each wrong amount told the person what came in and what went back; then the bank was confirmed.
  const told = db.rows('Activity').map((a: any) => a.supportingText as string);
  assert.equal(told.filter(x => x.startsWith('We received ')).length, 2);
  assert.match(told[0], /^We received ₦49, not ₦50\. ₦39 is on its way back/);
  assert.equal(db.rows('BankCheck')[0].outcome, 'MATCHED');
  assert.equal(told.at(-1), 'GTBank ••6789 is now your payout bank. ₦40 is on its way back to your bank account: the ₦50 you sent less the ₦10 bank transfer charge.');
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

  db.seed('BankCheck', { ...db.rows('BankCheck')[0], nameScore: 0.2, outcome: 'NOT_YOURS' });
  const wrongName: any = await v6Action(db.client(), { id: 'ada' }, 'ada', 'bankCheckStatus', { id: 'check' });
  assert.equal(wrongName.reason, undefined);
});

// ---- Outcomes a person signing up from abroad can meet (shared/bank-check-outcome.ts) ----
const callAs = (senderName: string, amount = 50, id = 'credit-1') => handler({
  headers: { 'verif-hash': env.BANK_CHECK_WEBHOOK_SECRET },
  isBase64Encoded: false,
  body: JSON.stringify({ id, amount, narration: 'CLR-ABCD', sender_account_name: senderName, sender_account_number: '0123456789', sender_bank_code: '058', sender_bank_name: 'GTBank' }),
} as any, {} as any, () => {});

test('a close match (a middle name added) is accepted', async (t) => {
  refundsOk(t);
  db.seed('User', { id: 'ada', nameLocked: true, legalFirstName: 'Ada', legalLastName: 'Okoro' });
  await callAs('ADA CHIOMA OKORO');
  const check = db.rows('BankCheck')[0];
  assert.equal(check.status, 'MATCHED');
  assert.ok(['MATCHED', 'CLOSE_MATCH'].includes(check.outcome));
  assert.equal(db.rows('PayoutDestination').length, 1);
});

test('a business account is refused even with their name on it, and the money goes back less the charge', async (t) => {
  const sent = transfers(t);
  await callAs('ADA OKORO VENTURES LTD');
  const check = db.rows('BankCheck')[0];
  assert.equal(check.status, 'MISMATCH');
  assert.equal(check.outcome, 'BUSINESS');
  assert.deepEqual(sent, [40]);
  assert.equal(db.rows('PayoutDestination').length, 0);
  const status: any = await (await import('../functions/growth-action/v6-actions')).v6Action(db.client(), { id: 'ada' }, 'ada', 'bankCheckStatus', { id: 'check' });
  assert.equal(status.outcome, 'BUSINESS');
  assert.equal(status.reason, undefined);
});

test('a new surname waits for proof and a person; nothing is added until then', async (t) => {
  refundsOk(t);
  await callAs('ADA BELLO');
  const check = db.rows('BankCheck')[0];
  assert.equal(check.status, 'REVIEW');
  assert.equal(check.outcome, 'SURNAME_CHANGED');
  assert.equal(check.senderAccountNumber, '0123456789');
  assert.equal(db.rows('PayoutDestination').length, 0);

  const { v6Action } = await import('../functions/growth-action/v6-actions');
  const me = { id: 'ada', identityId: 'eu-west-1:ada', legalFirstName: 'Ada', legalLastName: 'Okoro' };
  // Proof must be one of their own uploads.
  await assert.rejects(v6Action(db.client(), me, 'ada', 'bankCheckProof', { id: 'check', key: 'kyc/eu-west-1:someone/name-change/1.jpg' }));
  const before: any = await v6Action(db.client(), me, 'ada', 'bankCheckStatus', { id: 'check' });
  assert.equal(before.proofSent, false);
  const sentProof: any = await v6Action(db.client(), me, 'ada', 'bankCheckProof', { id: 'check', key: 'kyc/eu-west-1:ada/name-change/1.jpg' });
  assert.equal(sentProof.proofSent, true);
  assert.equal(db.rows('ExceptionCase').filter((c: any) => c.id === 'BANK-NAME-check').length, 1);
  const after: any = await v6Action(db.client(), me, 'ada', 'bankCheckStatus', { id: 'check' });
  assert.equal(after.status, 'REVIEW');
  assert.equal(after.proofSent, true);
});

test('a wrong amount is sent back less the charge, the check stays open, and the app is told what came in', async (t) => {
  const sent = transfers(t);
  await callAs('Ada Okoro', 500, 'credit-500');
  assert.deepEqual(sent, [490]);
  const check = db.rows('BankCheck')[0];
  assert.equal(check.status, 'PENDING');
  assert.equal(check.outcome, 'WRONG_AMOUNT');
  const status: any = await (await import('../functions/growth-action/v6-actions')).v6Action(db.client(), { id: 'ada' }, 'ada', 'bankCheckStatus', { id: 'check' });
  assert.equal(status.status, 'WRONG_AMOUNT');
  assert.equal(status.receivedAmount, 500);
  assert.equal(status.returned, 490);
});

test('every return is recorded as a payout and followed: one the bank later fails opens a staff case and tells the person', async (t) => {
  t.mock.method(globalThis, 'fetch', async (url: string) =>
    url.includes('/token') ? Response.json({ access_token: 'test' }) : Response.json({ status: 'success', data: { id: 'trf_bc' } }));
  assert.deepEqual(await call(50), { statusCode: 200, body: 'ok' });
  const row = db.table('Payout').get('CLRV-REF-credit-1')!;
  assert.equal(row.agreementId, 'BANK_CHECK'); assert.equal(row.reference, 'CLRV-REF-credit-1');
  assert.equal(row.amount, 40); assert.equal(row.status, 'PENDING'); assert.equal(row.flutterwaveId, 'trf_bc');
  assert.equal(row.payeeId, 'ada'); assert.deepEqual(row.participants, [], 'not a sale: kept out of statements and books');
  // The provider later says the transfer failed (as process-payouts' refresh or the transfer webhook would learn it).
  t.mock.restoreAll();
  const { installFlutterwave } = await import('../test-support/fake-backend');
  installFlutterwave({ transferRecords: { trf_bc: { id: 'trf_bc', reference: 'CLRV-REF-credit-1', amount: 40, destination_currency: 'NGN', status: 'FAILED' } } });
  const { refreshOutflow } = await import('../functions/shared/outflow-refresh');
  await refreshOutflow(db.client(), 'Payout', 'CLRV-REF-credit-1', 'token', 'sandbox');
  await refreshOutflow(db.client(), 'Payout', 'CLRV-REF-credit-1', 'token', 'sandbox');
  assert.equal(db.table('Payout').get('CLRV-REF-credit-1')!.status, 'FAILED');
  assert.deepEqual(db.rows('ExceptionCase').map(c => c.id), ['PAYOUT-FAILED-CLRV-REF-credit-1']);
  assert.equal(db.rows('ExceptionCase')[0].userId, 'ada');
  assert.equal(db.rows('Activity').filter(a => a.heading === 'Money back delayed').length, 1);
});

test('a return with an unclear answer is not sent again when the credit comes again, and the check then finishes', async (t) => {
  let first = true; const sent: string[] = [];
  t.mock.method(globalThis, 'fetch', async (url: string, init?: RequestInit) => {
    if (url.includes('/token')) return Response.json({ access_token: 'test' });
    sent.push(JSON.parse(String(init?.body)).reference);
    if (first) { first = false; return new Response('', { status: 503 }); }
    return Response.json({ status: 'success', data: { id: 'trf_again' } });
  });
  assert.deepEqual(await call(50), { statusCode: 502, body: 'refund unavailable' });
  assert.equal(db.rows('BankCheck')[0].status, 'PENDING');
  assert.deepEqual(await call(50), { statusCode: 200, body: 'ok' });
  assert.deepEqual(sent, ['CLRV-REF-credit-1'], 'sent once');
  assert.equal(db.rows('BankCheck')[0].status, 'MATCHED');
  assert.equal(db.table('Payout').get('CLRV-REF-credit-1')!.status, 'PENDING', 'left for the provider lookup to settle');
});

test('a credit we cannot match is returned on the record too', async (t) => {
  refundsOk(t);
  const res = await handler({ headers: { 'verif-hash': env.BANK_CHECK_WEBHOOK_SECRET }, isBase64Encoded: false,
    body: JSON.stringify({ id: 'stray', amount: 2000, narration: 'school fees', sender_account_name: 'Someone', sender_account_number: '1111111111', sender_bank_code: '044', sender_bank_name: 'Access' }) } as any, {} as any, () => {});
  assert.deepEqual(res, { statusCode: 200, body: 'refund submitted' });
  const row = db.table('Payout').get('CLRV-REF-stray')!;
  assert.equal(row.agreementId, 'BANK_CHECK'); assert.equal(row.amount, 1990); assert.equal(row.recipientAccountNumber, '1111111111');
  assert.equal(row.payeeId, undefined);
});

test('a return transfer that never answers is cut off and left pending, never marked failed or sent again', async (t) => {
  const { fastTimeouts, hang } = await import('../test-support/hanging-fetch');
  const { RETURN_TRANSFER_TIMEOUT_MS } = await import('../functions/bank-check-webhook/handler');
  const asked = fastTimeouts(t);
  const sent: string[] = [];
  let answer = false;
  t.mock.method(globalThis, 'fetch', async (url: string, init?: RequestInit) => {
    if (url.includes('/token')) return Response.json({ access_token: 'test' });
    sent.push(new Headers(init?.headers).get('X-Idempotency-Key') ?? '');
    return answer ? Response.json({ status: 'success', data: { id: 'trf_1' } }) : hang(init);
  });
  assert.deepEqual(await call(50), { statusCode: 502, body: 'refund unavailable' });
  assert.ok(asked.includes(RETURN_TRANSFER_TIMEOUT_MS), 'the transfer had its own timeout');
  assert.ok(RETURN_TRANSFER_TIMEOUT_MS < 20_000 - 5_000, 'fits the 20 s Lambda with room for the token and the answer');
  // Outcome unknown: the money may have gone, so the row stays pending for the lookup by reference.
  assert.equal(db.table('Payout').get('CLRV-REF-credit-1')!.status, 'PENDING');
  assert.equal(db.rows('BankCheck')[0].status, 'PENDING');
  assert.equal(db.rows('Activity').length, 0);
  // The provider's repeat of the credit finishes the check without a second transfer.
  answer = true;
  assert.deepEqual(await call(50), { statusCode: 200, body: 'ok' });
  assert.deepEqual(sent, ['CLRV-REF-credit-1'], 'sent once');
  assert.equal(db.rows('BankCheck')[0].status, 'MATCHED');
});
