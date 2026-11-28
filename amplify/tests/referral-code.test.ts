import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { ensureReferralCode, shortReferralCode, usersWithReferralCode } from '../functions/shared/referral-code';

test('codes are a short name plus three clear characters', () => {
  const code = shortReferralCode('Tunde', 'user-1');
  assert.match(code, /^TUNDE[2-9A-HJKMNP-Z]{3}$/);
  assert.equal(code, shortReferralCode('Tunde', 'user-1'), 'stable for the same person');
  assert.match(shortReferralCode('Oluwaseun', 'u'), /^OLUWA.{3}$/);
  assert.match(shortReferralCode('', 'u'), /^CLEER.{3}$/);
  assert.match(shortReferralCode('Adé-Ọlá', 'u'), /^ADEOL.{3}$/);
});

test('an old long code is replaced but still honoured, and taken codes are skipped', async () => {
  const db = new FakeDb(); const client = db.client() as any;
  const old = 'CLEER0123456789ABCDEF0123';
  db.seed('User', { id: 'u1', firstName: 'Tunde', referralCode: old });
  const taken = shortReferralCode('Tunde', 'u2', 0);
  db.seed('User', { id: 'other', firstName: 'Tunde', referralCode: taken });
  db.seed('User', { id: 'u2', firstName: 'Tunde' });
  const code = await ensureReferralCode(client, db.table('User').get('u1'), 'u1');
  assert.equal(code.length, 8);
  assert.equal(db.table('User').get('u1')!.referralCodeLegacy, old);
  assert.deepEqual((await usersWithReferralCode(client, old)).map(u => u.id), ['u1'], 'a friend using the old code still finds them');
  const second = await ensureReferralCode(client, db.table('User').get('u2'), 'u2');
  assert.notEqual(second, taken);
  assert.equal(await ensureReferralCode(client, db.table('User').get('u2'), 'u2'), second, 'kept once issued');
});
