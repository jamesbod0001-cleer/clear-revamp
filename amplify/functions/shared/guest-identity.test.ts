import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { verifyGuestBvn } from './guest-identity';
import { confirmGuestId, guestSession, guestSessionPhone, signGuestSession } from './guest-session';
import { hmac } from './limits';
import { RULES } from './rules';

// A guest is held to CBN Tier 1: their BVN must be registered to the very number the code was texted to.
const NG = '+2348031234567';
const PEPPER = 'pepper', SECRET = 'secret';
const BVN = '22222222222';
const provider = (record: any) => ({ name: 'test', lookupBvn: async () => record } as any);
const holder = { found: true, phones: ['08031234567', ''], firstName: 'Ngozi Ada', lastName: 'Eze', dob: '1994-02-11' };
const deps = (extra: any = {}) => ({ provider: provider(holder), pepper: PEPPER, limit: async () => true, ...extra });

test('limits sit inside Tier 1: ₦30,000 a deal and a day', () => {
  assert.equal(RULES.guestPay.perDeal, 30_000);
  assert.equal(RULES.guestPay.perDay, 30_000);
  assert.ok(RULES.guestPay.perMonth <= 100_000);
  assert.equal(RULES.guestPay.idTriesPerDay, 3);
});

test('a BVN registered to the same number passes, and is tied to that number', async () => {
  const db = new FakeDb();
  assert.deepEqual(await verifyGuestBvn(db.client(), NG, BVN, deps()), { firstName: 'Ngozi' });
  const claims = db.rows('IdentityClaim');
  assert.equal(claims.length, 1);
  assert.ok(!JSON.stringify(claims).includes(BVN), 'the BVN itself is never kept');
  assert.deepEqual(await verifyGuestBvn(db.client(), NG, BVN, deps()), { firstName: 'Ngozi' }, 'the same number again is fine');
});

test('refused: someone else’s BVN, a BVN on another number, under 18, not found, or on a Cleer account', async () => {
  const client = () => new FakeDb().client();
  await assert.rejects(verifyGuestBvn(client(), NG, BVN, deps({ provider: provider({ ...holder, phones: ['08099990000'] }) })), /ID_NOT_CONFIRMED/);
  await assert.rejects(verifyGuestBvn(client(), NG, BVN, deps({ provider: provider({ ...holder, dob: '2012-01-01' }) })), /ID_NOT_CONFIRMED/);
  await assert.rejects(verifyGuestBvn(client(), NG, BVN, deps({ provider: provider({ found: false }) })), /ID_NOT_CONFIRMED/);
  await assert.rejects(verifyGuestBvn(client(), NG, '1234', deps()), /BAD_BVN/);
  const db = new FakeDb();
  db.seed('IdentityClaim', { id: hmac(`BVN:${BVN}`, PEPPER), userId: 'tunde' });
  await assert.rejects(verifyGuestBvn(db.client(), NG, BVN, deps()), /HAS_ACCOUNT/);
});

test('one BVN can’t be used by two guest numbers', async () => {
  const db = new FakeDb();
  await verifyGuestBvn(db.client(), NG, BVN, deps());
  const other = '+2348098887777';
  await assert.rejects(verifyGuestBvn(db.client(), other, BVN, deps({ provider: provider({ ...holder, phones: ['08098887777'] }) })), /ID_NOT_CONFIRMED/);
});

test('too many tries, no provider, or a provider error refuse', async () => {
  const client = new FakeDb().client();
  await assert.rejects(verifyGuestBvn(client, NG, BVN, deps({ limit: async () => false })), /TOO_MANY/);
  await assert.rejects(verifyGuestBvn(client, NG, BVN, deps({ provider: { name: 'x' } })), /UNAVAILABLE/);
  await assert.rejects(verifyGuestBvn(client, NG, BVN, deps({ provider: { name: 'x', lookupBvn: async () => { throw new Error('down'); } } })), /UNAVAILABLE/);
  await assert.rejects(verifyGuestBvn(client, NG, BVN, deps({ pepper: '' })), /UNAVAILABLE/);
});

test('a phone-only session can’t pay; after the BVN check it can', async () => {
  const now = Date.now();
  const phoneOnly = signGuestSession(NG, now, SECRET);
  assert.equal(guestSessionPhone(phoneOnly, now, SECRET), null, 'paying needs the BVN check');
  assert.equal(guestSessionPhone(phoneOnly, now, SECRET, 'PHONE'), NG);
  const r = await confirmGuestId(phoneOnly, BVN, { ...deps(), client: new FakeDb().client(), secret: SECRET, enabled: true, now });
  assert.equal(guestSession(r.session, now, SECRET)?.tier, 'BVN');
  assert.equal(guestSessionPhone(r.session, now, SECRET), NG);
  assert.equal(r.firstName, 'Ngozi');
  await assert.rejects(confirmGuestId('forged.token', BVN, { ...deps(), client: new FakeDb().client(), secret: SECRET, enabled: true }), /SESSION_ENDED/);
  await assert.rejects(confirmGuestId(phoneOnly, BVN, { ...deps(), client: new FakeDb().client(), secret: SECRET, enabled: false }), /NOT_AVAILABLE/);
});
