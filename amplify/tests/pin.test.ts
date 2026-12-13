import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { checkPin, hashPin, pinFormatError, pinMatches, pinStatus, requireReleaseApproval, setPin, PIN_MAX_ATTEMPTS } from '../functions/shared/pin';

const db = new FakeDb();
const client: any = db.client();
beforeEach(() => db.tables.clear());

test('PIN format: six digits, and the easy guesses are refused', () => {
  assert.equal(pinFormatError('482916'), null);
  for (const bad of ['12345', '1234567', 'abcdef', '', null, 482916]) assert.equal(pinFormatError(bad), 'PIN_INVALID');
  for (const weak of ['000000', '111111', '123456', '654321', '121212']) assert.equal(pinFormatError(weak), 'PIN_TOO_WEAK');
});

test('a PIN is stored salted: same PIN, different hash; wrong PIN and tampered hash fail', () => {
  const a = hashPin('482916', 'pep'), b = hashPin('482916', 'pep');
  assert.notEqual(a, b);
  assert.ok(!a.includes('482916'));
  assert.ok(pinMatches('482916', a, 'pep'));
  assert.ok(!pinMatches('482917', a, 'pep'));
  assert.ok(!pinMatches('482916', a, 'other-pepper'));
  assert.ok(!pinMatches('482916', 'p1:zz', 'pep'));
  assert.ok(!pinMatches('482916', null));
});

test('set a first PIN, then changing it needs the current PIN', async () => {
  assert.deepEqual(await pinStatus(client, 'u'), { hasPin: false, locked: false });
  await setPin(client, 'u', { pin: '482916' });
  assert.equal((await pinStatus(client, 'u')).hasPin, true);
  await assert.rejects(setPin(client, 'u', { pin: '739204' }), /PIN_CURRENT_REQUIRED/);
  await assert.rejects(setPin(client, 'u', { pin: '739204', currentPin: '000001' }), /PIN_WRONG/);
  await setPin(client, 'u', { pin: '739204', currentPin: '482916' });
  assert.equal((await checkPin(client, 'u', '739204')).status, 'OK');
  assert.equal((await checkPin(client, 'u', '482916')).status, 'WRONG');
  await assert.rejects(setPin(client, 'u', { pin: '111111' }), /PIN_TOO_WEAK/);
});

test('five wrong PINs lock it for 30 minutes, even for the right PIN, then it unlocks', async () => {
  await setPin(client, 'u', { pin: '482916' });
  const t = Date.now();
  for (let i = 1; i < PIN_MAX_ATTEMPTS; i++) assert.deepEqual(await checkPin(client, 'u', '000001', '', t), { status: 'WRONG', attemptsLeft: PIN_MAX_ATTEMPTS - i });
  assert.equal((await checkPin(client, 'u', '000001', '', t)).status, 'LOCKED');
  assert.equal((await checkPin(client, 'u', '482916', '', t + 60_000)).status, 'LOCKED');
  assert.equal((await pinStatus(client, 'u')).locked, true);
  assert.equal((await checkPin(client, 'u', '482916', '', t + 31 * 60_000)).status, 'OK');
  assert.equal(db.rows('UserPin')[0].attempts, 0);
});

test('a correct PIN resets the wrong-try count', async () => {
  await setPin(client, 'u', { pin: '482916' });
  await checkPin(client, 'u', '000001'); await checkPin(client, 'u', '000002');
  assert.equal(db.rows('UserPin')[0].attempts, 2);
  assert.equal((await checkPin(client, 'u', '482916')).status, 'OK');
  assert.equal(db.rows('UserPin')[0].attempts, 0);
});

test('release approval: PIN when set, password fallback when not, and strict mode forces a PIN', async () => {
  const seen: unknown[] = [];
  const password = async (_s: string, p: unknown) => { seen.push(p); if (p !== 'good') throw new Error('REAUTH_FAILED'); };
  await assert.rejects(requireReleaseApproval(client, 'u', {}, { strict: true }), /PIN_NOT_SET/);
  await assert.rejects(requireReleaseApproval(client, 'u', { password: 'bad' }, { password }), /REAUTH_FAILED/);
  await requireReleaseApproval(client, 'u', { password: 'good' }, { password });
  await setPin(client, 'u', { pin: '482916' });
  // Once a PIN exists the password is no longer accepted in its place.
  await assert.rejects(requireReleaseApproval(client, 'u', { password: 'good' }, { password }), /PIN_REQUIRED/);
  await assert.rejects(requireReleaseApproval(client, 'u', { pin: '000001' }, { password }), /PIN_WRONG/);
  await requireReleaseApproval(client, 'u', { pin: '482916' }, { password });
  assert.deepEqual(seen, ['bad', 'good']);
});

test('a second lockout lasts an hour until a correct PIN resets the count', async () => {
  await setPin(client, 'u', { pin: '482916' });
  const t = Date.now();
  for (let i = 0; i < PIN_MAX_ATTEMPTS; i++) await checkPin(client, 'u', '000001', '', t);
  const second = t + 31 * 60_000;
  for (let i = 0; i < PIN_MAX_ATTEMPTS; i++) await checkPin(client, 'u', '000001', '', second);
  assert.equal((await checkPin(client, 'u', '482916', '', second + 31 * 60_000)).status, 'LOCKED');
  assert.equal((await checkPin(client, 'u', '482916', '', second + 61 * 60_000)).status, 'OK');
  assert.equal(db.rows('UserPin')[0].attempts, 0);
});
