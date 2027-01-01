import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { guardFunding, guardPaymentMethodResponse } = await import('../functions/flutterwave-proxy/limit-guard');
// The buyer pays the deal amount plus the Cleer fee: 1000 + 250.
const body = { payment_method_id: 'pmd-buyer', amount: 1250, reference: 'abcd1234-ref', account_type: 'dynamic', customer_id: 'cust-buyer', meta: { cleer_agreement_id: 'a' } };
beforeEach(() => {
  db.tables.clear();
  for (const id of ['buyer', 'seller']) db.seed('User', { id, accountStatus: 'ACTIVE', paymentCustomerSandboxId: `cust-${id}` });
  db.seed('Agreement', { id: 'a', amount: 1000, currency: 'NGN', status: 'AWAITING_FUNDING', initiatorRole: 'SENDER', acceptedAt: '2026-01-01T00:00:00Z', senderId: 'buyer', recipientId: 'seller', recipientAccountNumber: '0123456789', recipientBankCode: '044', participants: ['buyer', 'seller'] });
  // The buyer has already had their free first deal, so this one carries the fee.
  db.seed('Agreement', { id: 'earlier', amount: 1000, currency: 'NGN', status: 'RELEASED', fundedAt: '2026-01-01T00:00:00Z', senderId: 'buyer', recipientId: 'seller' });
  db.seed('IdentityClaim', { id: 'FREEDEAL|buyer|1', userId: 'freedeal:earlier' });
});
test('a buyer’s first deal is collected with no fee, and the fee-inclusive amount is refused', async () => {
  db.table('IdentityClaim').delete('FREEDEAL|buyer|1');
  await assert.rejects(call('POST', '/charges'), /PRICE_CHANGED/);
  await call('POST', '/charges', { ...body, amount: 1000 });
  assert.equal(db.table('Agreement').get('a')!.feeWaived, true);
});
const call = (method: string, route: string, payload = body, sub = 'buyer') => guardFunding(method, route, null, { sub }, JSON.stringify(payload));
test('funding rejects altered amounts, foreign customers, static topups and wrong currencies', async () => {
  await assert.rejects(call('POST', '/charges', { ...body, amount: 1 }), /PRICE_CHANGED/);
  await assert.rejects(call('POST', '/charges', { ...body, customer_id: 'cust-seller' }), /CUSTOMER_MUST_BE_CALLER/);
  await assert.rejects(call('POST', '/virtual-accounts', { ...body, account_type: 'static' }), /INVALID_PAYMENT/);
  await assert.rejects(call('POST', '/charges', { ...body, currency: 'USD' } as any), /INVALID_PAYMENT/);
  const first = JSON.parse((await call('POST', '/charges'))!);
  const retry = JSON.parse((await call('POST', '/charges'))!);
  assert.equal(first['X-Idempotency-Key'], retry['X-Idempotency-Key']);
});
test('a customer cannot retrieve or authorize another customer charge or payment method', async () => {
  db.seed('Transaction', { id: 'tx', flutterwaveId: 'chg-private', reference: 'private-ref', owner: 'seller' });
  for (const [method, route] of [['GET', '/charges/chg-private'], ['PUT', '/charges/chg-private'], ['GET', '/charges?reference=private-ref']]) await assert.rejects(call(method, route), /NOT_FOUND/);
  await assert.rejects(guardPaymentMethodResponse('buyer', { data: { customer_id: 'cust-seller' } }), /CUSTOMER_MUST_BE_CALLER/);
});

test('a durable collection intent exists before the provider is called and is reused after confirmation', async () => {
  const { prepareCollection, saveCollectionResponse } = await import('../functions/flutterwave-proxy/limit-guard');
  const first = await prepareCollection('POST', '/charges', JSON.stringify(body), 'buyer');
  const retry = await prepareCollection('POST', '/charges', JSON.stringify(body), 'buyer');
  assert.equal(first!.id, retry!.id); assert.equal(db.rows('Transaction').length, 1);
  assert.equal(first!.flutterwaveId, `requested_${body.reference}`);
  await saveCollectionResponse(first!.id, { data: { id: 'chg_accepted' } });
  assert.equal(db.rows('Transaction')[0].flutterwaveId, 'chg_accepted');
  const { ownTransactionByReference } = await import('../functions/shared/collection-attempt');
  db.seed('Agreement', { ...db.rows('Agreement')[0], status: 'IN_PROGRESS' });
  db.seed('Transaction', { ...db.rows('Transaction')[0], status: 'SUCCESSFUL' });
  assert.equal((await ownTransactionByReference(db.client(), body.reference, 'a', 'buyer')).id, first!.id);
  await assert.rejects(ownTransactionByReference(db.client(), body.reference, 'a', 'seller'), /already bound/);
});

test('the proxy persists intent before collection and rejects a foreign payment method', async () => {
  const { handler } = await import('../functions/flutterwave-proxy/handler');
  let foreign = true, calls = 0;
  const previous = globalThis.fetch;
  globalThis.fetch = (async (url: string) => {
    const json = (data: any) => new Response(JSON.stringify(data), { status: 200 });
    if (String(url).includes('/token')) return json({ access_token: 'token' });
    if (String(url).includes('/payment-methods/')) return json({ data: { customer_id: foreign ? 'cust-seller' : 'cust-buyer' } });
    if (String(url).endsWith('/charges')) {
      calls++; assert.equal(db.rows('Transaction').length, 1);
      assert.equal(db.rows('Transaction')[0].flutterwaveId, `requested_${body.reference}`);
      return json({ data: { id: 'chg_accepted' } });
    }
    throw new Error('Unexpected provider request');
  }) as typeof fetch;
  const event: any = { identity: { sub: 'buyer' }, arguments: { method: 'POST', endpoint: '/charges', payload: JSON.stringify(body) } };
  try {
    await assert.rejects((handler as any)(event)); assert.equal(calls, 0); assert.equal(db.rows('Transaction').length, 0);
    foreign = false;
    await (handler as any)(event);
    assert.equal(calls, 1); assert.equal(db.rows('Transaction')[0].flutterwaveId, 'chg_accepted');
  } finally { globalThis.fetch = previous; }
});

test('bank-name lookups have a per-account daily budget so names cannot be harvested', async () => {
  const { guardAccountResolve, RESOLVE_DAILY_LIMIT } = await import('../functions/flutterwave-proxy/limit-guard');
  await guardAccountResolve('GET', '/banks', 'buyer'); // other routes are not counted
  for (let i = 0; i < RESOLVE_DAILY_LIMIT; i++) await guardAccountResolve('POST', '/banks/account-resolve', 'buyer');
  await assert.rejects(guardAccountResolve('POST', '/banks/account-resolve', 'buyer'), /RESOLVE_LIMIT/);
  await guardAccountResolve('POST', '/banks/account-resolve', 'seller'); // budgets are per account
  await assert.rejects(guardAccountResolve('POST', '/banks/account-resolve', undefined), /UNAUTHENTICATED/);
});

test('a provider refusal reaches the app with its code in front of the message', async () => {
  const { handler } = await import('../functions/flutterwave-proxy/handler');
  const previous = globalThis.fetch;
  globalThis.fetch = (async (url: string) => {
    const json = (data: any, status = 200) => new Response(JSON.stringify(data), { status });
    if (String(url).includes('/token')) return json({ access_token: 'token' });
    if (String(url).includes('/payment-methods/')) return json({ data: { customer_id: 'cust-buyer' } });
    if (String(url).endsWith('/charges')) return json({ status: 'failed', error: { code: '1140400', message: 'Charge not successful' } }, 400);
    throw new Error('Unexpected provider request');
  }) as typeof fetch;
  const event: any = { identity: { sub: 'buyer' }, arguments: { method: 'POST', endpoint: '/charges', payload: JSON.stringify(body) } };
  try {
    await assert.rejects((handler as any)(event), (error: any) => error.name === '1140400' && error.message === '1140400|Charge not successful');
  } finally { globalThis.fetch = previous; }
});

test('bank transfer and USSD collect the buyer’s payment fee, the same total as a card', async () => {
  // The old amount without the fee would leave Cleer paying the buyer's fee: refused.
  await assert.rejects(call('POST', '/virtual-accounts', { ...body, amount: 1000 }), /PRICE_CHANGED/);
  await call('POST', '/virtual-accounts', body);
  // Who pays the fee decides the total: the seller (nothing added for the buyer).
  db.seed('Agreement', { ...db.rows('Agreement')[0], feeBearer: 'RECIPIENT' });
  await call('POST', '/virtual-accounts', { ...body, amount: 1000 });
  // An unpaid deal still carrying a waiver from a retired fee-free promo pays the fee like any other.
  db.seed('Agreement', { ...db.rows('Agreement')[0], feeBearer: 'SENDER', feeWaived: true });
  await assert.rejects(call('POST', '/virtual-accounts', { ...body, amount: 1000 }), /PRICE_CHANGED/);
  assert.equal(db.rows('Agreement')[0].feeWaived, false, 'the waiver comes off before anything is collected');
  await call('POST', '/virtual-accounts', body);
  db.seed('Agreement', { ...db.rows('Agreement')[0], feeBearer: 'SPLIT', feeWaived: false });
  await call('POST', '/virtual-accounts', { ...body, amount: 1125 });
  // The payment record holds what the buyer is asked to send.
  db.seed('Agreement', { ...db.rows('Agreement')[0], feeBearer: 'SENDER' });
  const { prepareCollection } = await import('../functions/flutterwave-proxy/limit-guard');
  const intent = await prepareCollection('POST', '/virtual-accounts', JSON.stringify({ ...body, reference: 'transfer-ref-1' }), 'buyer');
  assert.equal(intent!.amount, 1250);
});

test('a provider that never answers is cut off inside the Lambda: a charge is "may still go through", a read is "unavailable"', async (t) => {
  const { fastTimeouts, hang } = await import('../test-support/hanging-fetch');
  const { handler, PROVIDER_BUDGET_MS } = await import('../functions/flutterwave-proxy/handler');
  const asked = fastTimeouts(t);
  t.mock.method(globalThis, 'fetch', async (url: string, init?: RequestInit) => {
    if (String(url).includes('/token')) return Response.json({ access_token: 'token' });
    if (String(url).includes('/payment-methods/')) return Response.json({ data: { customer_id: 'cust-buyer' } });
    return hang(init); // the charge and the bank list never answer
  });
  const charge: any = { identity: { sub: 'buyer' }, arguments: { method: 'POST', endpoint: '/charges', payload: JSON.stringify(body) } };
  await assert.rejects((handler as any)(charge), (e: any) => e.name === 'PAYMENT_PENDING' && /may still go through/.test(e.message));
  // Never "failed": the intent stays pending under its reference for the webhook / reconciliation.
  const intent = db.rows('Transaction')[0];
  assert.equal(intent.status, 'PENDING'); assert.equal(intent.flutterwaveId, `requested_${body.reference}`);
  const banks: any = { identity: { sub: 'buyer' }, arguments: { method: 'GET', endpoint: '/banks?country=NG' } };
  await assert.rejects((handler as any)(banks), (e: any) => e.name === 'PAYMENT_SERVICE_UNAVAILABLE');
  assert.ok(asked.length >= 2 && asked.every(ms => ms > 0 && ms <= 15_000));
  assert.ok(PROVIDER_BUDGET_MS <= 25_000 - 5_000, 'leaves the 25 s Lambda time to record and answer');
});

test('a charge the time budget stops before sending is "unavailable, try again", never "may still go through"', async (t) => {
  const { handler } = await import('../functions/flutterwave-proxy/handler');
  let calls = 0;
  const start = 1_900_000_000_000;
  // The first clock read starts the budget; every read after it is 19.5 s later, with under 1 s left.
  t.mock.method(Date, 'now', () => (calls++ === 0 ? start : start + 19_500));
  const sent: string[] = [];
  t.mock.method(globalThis, 'fetch', async (url: string) => {
    sent.push(String(url));
    if (String(url).includes('/token')) return Response.json({ access_token: 'token', expires_in: 600 });
    if (String(url).includes('/payment-methods/')) return Response.json({ data: { customer_id: 'cust-buyer' } });
    return Response.json({ data: {} });
  });
  const charge: any = { identity: { sub: 'buyer' }, arguments: { method: 'POST', endpoint: '/charges', payload: JSON.stringify({ ...body, reference: 'budget-ref-1' }) } };
  await assert.rejects((handler as any)(charge), (e: any) => e.name === 'PAYMENT_SERVICE_UNAVAILABLE' && !/may still go through/.test(e.message));
  assert.ok(!sent.some(u => /\/charges(\?|$)/.test(new URL(u).pathname + '?')), 'the charge was never sent');
});
