import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { adoptLegacyCustomer, customerAddressFor, customerField } from '../functions/shared/payment-customer';

const db = new FakeDb(); const client: any = db.client();
beforeEach(() => { db.tables.clear(); db.seed('User', { id: 'user-1', flutterwaveCustomerId: 'cus_legacy1' }); });
const answer = (status: number, body: unknown) => (async () => new Response(JSON.stringify(body), { status })) as unknown as typeof fetch;
const run = (fetchImpl: typeof fetch, extra: any = {}) => adoptLegacyCustomer({ client, sub: 'user-1', legacyId: 'cus_legacy1', businessEnv: 'sandbox', accessToken: async () => 't', fetchImpl, ...extra });

test("a legacy customer is adopted only when Flutterwave confirms it is this account's own address", async () => {
  const id = await run(answer(200, { data: { id: 'cus_legacy1', email: 'USER-1@cleerpayments.com' } }));
  assert.equal(id, 'cus_legacy1');
  assert.equal(db.rows('User')[0].paymentCustomerSandboxId, 'cus_legacy1');
  assert.equal(db.rows('User')[0].paymentCustomerLiveId, undefined);
});

test('another account\'s customer, a wrong ID, the other environment or a broken reply is never adopted', async () => {
  assert.equal(await run(answer(200, { data: { id: 'cus_legacy1', email: 'someone-else@cleerpayments.com' } })), null);
  assert.equal(await run(answer(200, { data: { id: 'cus_other', email: 'user-1@cleerpayments.com' } })), null);
  assert.equal(await run(answer(404, { message: 'not found' })), null);
  assert.equal(await run(answer(200, { nothing: true })), null);
  assert.equal(await run((async () => { throw new Error('network'); }) as any), null);
  assert.equal(await run(answer(200, { data: { id: 'cus/../x', email: 'user-1@cleerpayments.com' } }), { legacyId: 'cus/../x' }), null);
  assert.equal(await run(answer(200, {}), { legacyId: undefined }), null);
  assert.equal(db.rows('User')[0].paymentCustomerSandboxId, undefined);
});

test('the address and field follow the environment', () => {
  assert.equal(customerAddressFor('Ab-1'), 'ab-1@cleerpayments.com');
  assert.equal(customerField('prod'), 'paymentCustomerLiveId');
  assert.equal(customerField('sandbox'), 'paymentCustomerSandboxId');
});
