import test from 'node:test';
import assert from 'node:assert/strict';
import { identitySandbox } from '../functions/shared/business-env';
import { dojahConfiguration } from '../functions/shared/providers/dojah';

test('the identity sandbox switch only turns on for a testing-branch deploy that asks for it', () => {
  assert.equal(identitySandbox({ AWS_BRANCH: 'testing', IDENTITY_SANDBOX: 'true' } as any), 'true');
  assert.equal(identitySandbox({ AWS_BRANCH: 'main', IDENTITY_SANDBOX: 'true' } as any), 'false');
  assert.equal(identitySandbox({ AWS_BRANCH: 'testing' } as any), 'false');
  assert.equal(identitySandbox({ IDENTITY_SANDBOX: 'true' } as any), 'false');
  assert.equal(identitySandbox({ AWS_BRANCH: 'testing-admin', IDENTITY_SANDBOX: 'true' } as any), 'false');
});

test('live payments still use live Dojah unless the switch is on; the switch selects the sandbox', () => {
  assert.equal(dojahConfiguration({ AMPLIFY_DATA_BUSINESS_ENV: 'prod' } as any).base, 'https://api.dojah.io');
  assert.equal(dojahConfiguration({ AMPLIFY_DATA_BUSINESS_ENV: 'prod', IDENTITY_SANDBOX: 'true' } as any).base, 'https://sandbox.dojah.io');
  assert.equal(dojahConfiguration({ AMPLIFY_DATA_BUSINESS_ENV: 'prod', IDENTITY_SANDBOX: 'false' } as any).base, 'https://api.dojah.io');
  // A mismatched base URL is still refused in both directions.
  assert.throws(() => dojahConfiguration({ AMPLIFY_DATA_BUSINESS_ENV: 'prod', DOJAH_BASE_URL: 'https://sandbox.dojah.io' } as any));
  assert.throws(() => dojahConfiguration({ AMPLIFY_DATA_BUSINESS_ENV: 'prod', IDENTITY_SANDBOX: 'true', DOJAH_BASE_URL: 'https://api.dojah.io' } as any));
});
