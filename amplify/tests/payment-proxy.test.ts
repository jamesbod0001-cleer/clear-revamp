import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { guardFunding, guardPaymentMethodResponse } = await import('../functions/flutterwave-proxy/limit-guard');
const body = { payment_method_id: 'pmd-buyer', amount: 1000, reference: 'abcd1234-ref', account_type: 'dynamic', customer_id: 'cust-buyer', meta: { cleer_agreement_id: 'a' } };
beforeEach(() => {
  db.tables.clear();
  for (const id of ['buyer', 'seller']) db.seed('User', { id, accountStatus: 'ACTIVE', paymentCustomerSandboxId: `cust-${id}` });
  db.seed('Agreement', { id: 'a', amount: 1000, currency: 'NGN', status: 'AWAITING_FUNDING', initiatorRole: 'SENDER', acceptedAt: '2026-01-01T00:00:00Z', senderId: 'buyer', recipientId: 'seller', recipientAccountNumber: '0123456789', recipientBankCode: '044', participants: ['buyer', 'seller'] });
});
const call = (method: string, route: string, payload = body, sub = 'buyer') => guardFunding(method, route, null, { sub }, JSON.stringify(payload));
test('funding rejects altered amounts, foreign customers, static topups and wrong currencies', async () => {
  await assert.rejects(call('POST', '/charges', { ...body, amount: 1 }), /INVALID_PAYMENT/);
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
