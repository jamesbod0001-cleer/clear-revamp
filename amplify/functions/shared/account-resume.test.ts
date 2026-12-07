import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { resumeAccount } from './account-resume';
import { sellerMayAcceptOrders } from './public-seller';

test('signing in ends the user’s own pause, so the seller can take orders again', async () => {
  const db = new FakeDb();
  const client: any = db.client();
  db.seed('User', { id: 'u', accountStatus: 'PAUSED' });
  assert.equal(sellerMayAcceptOrders(db.rows('User')[0]), false);
  assert.deepEqual(await resumeAccount(client, 'u', true), { ok: true, resumed: true, message: 'Welcome back. Your account is active again.' });
  assert.equal(db.rows('User')[0].accountStatus, 'ACTIVE');
});

test('a sign-in never lifts a staff freeze or reopens a closed account, and is quiet for an active one', async () => {
  for (const status of ['FROZEN', 'CLOSED', 'SUSPENDED', 'ACTIVE', undefined]) {
    const db = new FakeDb();
    db.seed('User', { id: 'u', accountStatus: status });
    assert.deepEqual(await resumeAccount(db.client(), 'u', true), { ok: true, resumed: false });
    assert.equal(db.rows('User')[0].accountStatus, status);
    await assert.rejects(resumeAccount(db.client(), 'u', false), /NOT_PAUSED/);
  }
});
