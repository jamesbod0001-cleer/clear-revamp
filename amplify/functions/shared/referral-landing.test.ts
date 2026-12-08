import assert from 'node:assert/strict';
import test from 'node:test';
import { referrerView } from './referral-landing';

const tunde = { id: 'u1', firstName: 'Tunde', lastName: 'Adeyemi', phoneNumber: '+2348012345678', email: 'tunde@example.com', referralCode: 'TUNDE8K2',
  kycTier: 'NIN', isPhoneVerified: true, accountStatus: 'ACTIVE', trustScore: 82, completedCount: 12 };
const client = (users: any[]) => ({ models: { User: { list: async () => ({ data: users, nextToken: null }) } } });

test('Referral-Landing: an invite link shows who it is from, and only what is already public', async () => {
  const r: any = await referrerView(client([tunde]), 'tunde8k2');
  assert.deepEqual(r, { found: true, name: 'Tunde A.', verified: true, trust: 82, completed: 12 });
  const text = JSON.stringify(r);
  for (const secret of ['+234', 'example.com', 'u1', 'Adeyemi']) assert.equal(text.includes(secret), false, secret);
});

test('an old long code still names its holder', async () => {
  const old = { ...tunde, referralCode: 'TUNDE8K2', referralCodeLegacy: 'CLEER0123456789ABCDEF0123' };
  assert.equal(((await referrerView(client([old]), 'CLEER0123456789ABCDEF0123')) as any).name, 'Tunde A.');
});

test('a code nobody holds, a badly formed one, or a frozen or closed account names nobody', async () => {
  assert.deepEqual(await referrerView(client([]), 'NOBODY99'), { found: false });
  for (const bad of ['', 'ab', '../x', 'TUNDE 8K2', null, 42, 'X'.repeat(26)]) assert.deepEqual(await referrerView(client([tunde]), bad), { found: false }, String(bad));
  for (const accountStatus of ['FROZEN', 'CLOSED']) assert.deepEqual(await referrerView(client([{ ...tunde, accountStatus }]), 'TUNDE8K2'), { found: false }, accountStatus);
  // Two holders of one code should never happen; if it does, the page names neither.
  assert.deepEqual(await referrerView(client([tunde, { ...tunde, id: 'u2' }]), 'TUNDE8K2'), { found: false });
});

test('someone new, or paused, is shown without a score they have not earned', async () => {
  const fresh: any = await referrerView(client([{ ...tunde, trustScore: null, completedCount: 0, kycTier: 'PHONE' }]), 'TUNDE8K2');
  assert.deepEqual(fresh, { found: true, name: 'Tunde A.', verified: false, trust: null, completed: 0 });
  const paused: any = await referrerView(client([{ ...tunde, accountStatus: 'PAUSED' }]), 'TUNDE8K2');
  assert.equal(paused.found, true);
  assert.equal(paused.trust, null);
  assert.equal(paused.completed, 0);
});
