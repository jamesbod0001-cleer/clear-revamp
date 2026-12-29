import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
Object.assign(process.env, { IDENTITY_PROVIDER: 'dojah', IDENTITY_SANDBOX: 'true', DOJAH_SECRET_KEY: 'raw-test-key', DOJAH_APP_ID: 'sandbox-app' });
const { handler } = await import('../functions/verify-business/handler');

const originalFetch = globalThis.fetch;
let status = 'ACTIVE';
let calls: string[] = [];
const lookup = () => handler({ identity: { sub: 'seller' }, fieldName: 'lookupBusiness', arguments: { type: 'BN', number: '1234567' } });

beforeEach(() => {
  db.tables.clear();
  calls = [];
  db.seed('User', { id: 'seller', kycTier: 'NIN', legalFirstName: 'Tunde', legalLastName: 'Bakare' });
  globalThis.fetch = (async (url: string) => {
    calls.push(new URL(url).pathname);
    return Response.json({ entity: { company_name: 'TUNDE GADGETS', status } });
  }) as typeof fetch;
});
test.after(() => { globalThis.fetch = originalFetch; });

test('an active business is found, and the lookup does not claim to know whether the caller is on the record', async () => {
  status = 'ACTIVE';
  const found: any = await lookup();
  assert.equal(found.found, true);
  assert.equal(found.registeredName, 'TUNDE GADGETS');
  assert.equal(found.nameOnRecord, undefined);
  assert.deepEqual(calls, ['/api/v1/kyc/cac/basic']);
});

test('a business that is not active is refused at lookup, before any role or document is asked for', async () => {
  status = 'INACTIVE';
  await assert.rejects(lookup(), (e: Error) => e.message === 'INACTIVE|This business is not active on the CAC register.');
});

test('CAC lookups are paid calls, so each person gets a daily allowance', async () => {
  status = 'ACTIVE';
  (globalThis as any).__rateCounts = new Map();
  try {
    for (let i = 0; i < 20; i++) await lookup();
    assert.equal(calls.length, 20);
    await assert.rejects(lookup(), (e: Error) => e.message.startsWith('TOO_MANY|'));
    assert.equal(calls.length, 20, 'no provider call once the allowance is used');
    // Another person still has their own allowance.
    db.seed('User', { id: 'other', kycTier: 'NIN', legalFirstName: 'Ada', legalLastName: 'Obi' });
    await handler({ identity: { sub: 'other' }, fieldName: 'lookupBusiness', arguments: { type: 'BN', number: '1234567' } });
    assert.equal(calls.length, 21);
  } finally { delete (globalThis as any).__rateCounts; }
});

test('submitting a business has its own daily allowance before the paid CAC call', async () => {
  status = 'ACTIVE';
  db.seed('User', { id: 'seller', kycTier: 'NIN', legalFirstName: 'Tunde', legalLastName: 'Bakare', identityId: 'idn' });
  (globalThis as any).__rateCounts = new Map([['cacSubmit#seller', 10]]);
  try {
    await assert.rejects(handler({ identity: { sub: 'seller' }, fieldName: 'submitBusinessVerification',
      arguments: { type: 'BN', number: '1234567', role: 'proprietor', businessName: 'TUNDE GADGETS', documentKeys: ['kyb/idn/cert.pdf'] } }),
    (e: Error) => e.message.startsWith('TOO_MANY|'));
    assert.deepEqual(calls, []);
  } finally { delete (globalThis as any).__rateCounts; }
});

test('the deployed function is given the rate table, or every business check would fail as unavailable', async () => {
  const { readFileSync } = await import('node:fs');
  const backend = readFileSync(new URL('../backend.ts', import.meta.url), 'utf8');
  assert.match(backend, /aiBudget\.grantReadWriteData\(backend\.verifyBusiness\.resources\.lambda\)/);
  assert.match(backend, /\(backend\.verifyBusiness\.resources\.lambda as LambdaFn\)\.addEnvironment\('AI_BUDGET_TABLE', aiBudget\.tableName\)/);
});
