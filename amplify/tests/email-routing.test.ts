import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

(globalThis as any).__fakeClient = new FakeDb().client();
process.env.EMAIL_SIGNUP_ENABLED = 'true';
const { handler } = await import('../functions/public-lookup/handler');

test('email mutation accepts Amplify root fieldName events without an info object', async () => {
  // Invalid handle reaches the email validator before any storage/provider call.
  await assert.rejects(handler({ fieldName: 'emailSignup', typeName: 'Mutation', arguments: { action: 'confirm', input: { handle: 'invalid', code: '000000' } } }), /SIGNUP_SESSION_EXPIRED/);
});

test('query lookups cannot invoke stateful email signup or cleanup operations', async () => {
  await assert.rejects(handler({ fieldName: 'publicLookup', arguments: { kind: 'emailSignupStart', params: { handle: 'invalid' } } }), /UNKNOWN_KIND/);
  await assert.rejects(handler({ fieldName: 'emailSignup', arguments: { action: 'cleanup', input: {} } }), /UNKNOWN_KIND/);
});
