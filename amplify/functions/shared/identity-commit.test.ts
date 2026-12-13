import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { commitVerifiedIdentity } from './identity-commit';
import { personVariantKey } from './identity-policy';

test('a conflicting identity claim leaves neither a new canonical claim nor verified evidence', async () => {
  const db = new FakeDb();
  const client = db.client();
  const identity = { id: 'other-check', userId: 'other' };
  const results = await Promise.all([
    commitVerifiedIdentity(client, ['id-one', 'variant'], { id: 'first-check', userId: 'first' }),
    commitVerifiedIdentity(client, ['id-two', 'variant'], identity),
  ]);
  assert.equal(results.filter(Boolean).length, 1);
  assert.equal(db.rows('IdentityVerification').length, 1);
  assert.equal(db.rows('IdentityClaim').length, 2);
});

test('names with the same first initial, surname and birthday produce a review match', () => {
  const first = personVariantKey('Chidi', 'Okafor', '1990-05-16');
  assert.ok(first);
  assert.equal(first, personVariantKey('Chidiebere', 'Okafor', '1990-05-16'));
  assert.notEqual(first, personVariantKey('Chidiebere', 'Okafor', '1990-05-17'));
});
