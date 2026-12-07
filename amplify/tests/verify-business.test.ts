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
