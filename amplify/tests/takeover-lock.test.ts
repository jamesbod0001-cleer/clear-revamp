import test from 'node:test';
import assert from 'node:assert/strict';
import { hmac } from '../functions/shared/limits';
import { RULES } from '../functions/shared/rules';
import { SELFIE_MATCH_THRESHOLD } from '../functions/shared/providers/dojah';
import {
  callerDeviceKey, UNIDENTIFIED_DEVICE, confirmItWasMe, lockAlertText, signInAlert, signInAlertText, SIGN_IN_ALERT_TARGET, deviceStanding, guardBankChange, lockStatus, proveByFace, proveForBankChange, readLock, refuseWhileLocked, secureAccount, takeoverLockEnabled,
} from '../functions/shared/takeover-lock';
import { saveDeviceLabel } from '../functions/shared/device-labels';

/**
 * Sample account: Ngozi has used Cleer on her Tecno for three months. At 2:14 AM someone signs in to her account on a
 * Tecno Spark it has never been used on and at once tries to change the payout bank.
 */
const H = 3_600_000;
const NOW = Date.parse('2026-12-08T01:14:00Z');
const ON = { TAKEOVER_LOCK_ENABLED: 'true', ACCOUNT_SECURITY_TABLE: 'security', USER_POOL_ID: 'pool' };
const OFF = { ...ON, TAKEOVER_LOCK_ENABLED: 'false' };
const OLD_PHONE = 'eu-west-1_old-phone', NEW_PHONE = 'eu-west-1_new-phone';
const PASSWORD = 'Market-day-2026', NIN = '70123456789', PEPPER = 'test-pepper';
const PASS = SELFIE_MATCH_THRESHOLD / 100;

class Table {
  rows = new Map<string, any>();
  async send(command: any): Promise<any> {
    const kind = command.constructor.name, input = command.input;
    if (kind === 'GetCommand') return { Item: this.rows.get(input.Key.id) };
    if (kind === 'DeleteCommand') { this.rows.delete(input.Key.id); return {}; }
    if (kind === 'UpdateCommand') {
      // Only the one update the code makes: using up an ID-check pass.
      const row = this.rows.get(input.Key.id);
      if (!row || row.passedUntil !== input.ExpressionAttributeValues[':p']) { const e = new Error('changed'); e.name = 'ConditionalCheckFailedException'; throw e; }
      delete row.passedUntil;
      return {};
    }
    if (kind === 'BatchGetCommand') {
      const [table, { Keys }] = Object.entries(input.RequestItems)[0] as [string, { Keys: { id: string }[] }];
      return { Responses: { [table]: Keys.map(k => this.rows.get(k.id)).filter(Boolean) } };
    }
    if (kind === 'PutCommand') {
      if (input.ConditionExpression && this.rows.has(input.Item.id)) { const e = new Error('exists'); e.name = 'ConditionalCheckFailedException'; throw e; }
      this.rows.set(input.Item.id, { ...input.Item });
      return {};
    }
    throw new Error(`unexpected ${kind}`);
  }
}

class SignIn {
  sent: [string, any][] = [];
  constructor(public devices: any[]) {}
  async send(command: any): Promise<any> {
    const kind = command.constructor.name, input = command.input;
    this.sent.push([kind, input]);
    if (kind === 'ListUsersCommand') return { Users: [{ Username: 'ngozi' }] };
    if (kind === 'AdminListDevicesCommand') return { Devices: this.devices };
    return {};
  }
  did = (kind: string) => this.sent.filter(s => s[0] === kind).map(s => s[1]);
}

const device = (key: string, name: string, createdMsAgo: number) => ({ DeviceKey: key, DeviceCreateDate: new Date(NOW - createdMsAgo), DeviceAttributes: [{ Name: 'device_name', Value: name }] });
const bothPhones = () => [device(OLD_PHONE, 'Tecno Camon 20', 90 * 24 * H), device(NEW_PHONE, 'Tecno Spark', 5 * 60_000)];

function account(over: any = {}) {
  const user: any = { id: 'ngozi', kycTier: 'NIN', identityId: 'id-ngozi', firstPayoutHoldUntil: null, ...over };
  const claims = new Map<string, any>([[hmac(NIN, PEPPER), { userId: 'ngozi' }]]);
  return {
    user, claims,
    models: {
      User: { get: async () => ({ data: user }), update: async (patch: any) => { Object.assign(user, patch); return { data: user }; } },
      IdentityClaim: { get: async ({ id }: any) => ({ data: claims.get(id) ?? null }) },
    },
  };
}

const passwords = { tried: [] as unknown[] };
const checkPassword = async (_sub: string, input: { password?: unknown }) => {
  passwords.tried.push(input.password);
  if (input.password !== PASSWORD) { const e = new Error('REAUTH_FAILED|Your password or verification code wasn’t accepted.'); e.name = 'REAUTH_FAILED'; throw e; }
};

/** Locks Ngozi's account the way the intruder's bank change does. */
async function locked(source = ON) {
  const store = new Table(), cognito = new SignIn(bothPhones()), client = account(), alerts: any[] = [];
  const r: any = await guardBankChange(client, 'ngozi', NEW_PHONE, { cognito, store, source, now: NOW, alert: async (_c, sub, _u, lock) => { alerts.push([sub, lock.deviceName]); } });
  return { store, cognito, client, r, alerts };
}

test('Alerts-Map: the owner is told once, by name of the phone, when the account is locked', async () => {
  const { alerts, store, cognito, client } = await locked();
  assert.deepEqual(alerts, [['ngozi', 'Tecno Spark']]);
  // Asking again while locked doesn't alert again.
  await guardBankChange(client, 'ngozi', NEW_PHONE, { cognito, store, source: ON, now: NOW + 60_000, alert: async () => { alerts.push(['again']); } });
  assert.equal(alerts.length, 1);
  const { heading, body } = lockAlertText({ deviceName: 'Tecno Spark' });
  assert.equal(heading, 'We locked your account to keep it safe');
  assert.match(body, /a new phone \(Tecno Spark\) tried to change your payout bank/);
  assert.match(body, /never ask for your PIN or a code/);
});

test('the switch is off unless it is turned on, and off means nothing is ever locked', async () => {
  assert.equal(takeoverLockEnabled({}), false);
  assert.equal(takeoverLockEnabled({ TAKEOVER_LOCK_ENABLED: 'true' }), true);
  const { store, client, r } = await locked(OFF);
  assert.deepEqual(r, { allowed: true });
  assert.equal(store.rows.size, 0);
  assert.equal(client.user.firstPayoutHoldUntil, null);
  assert.deepEqual(await lockStatus('ngozi', NEW_PHONE, { store, source: OFF }), { enabled: false, locked: false });
  await refuseWhileLocked('ngozi', store, OFF);
});

test('the device is the one named in the sign-in token, and nothing else', () => {
  assert.equal(callerDeviceKey({ identity: { claims: { device_key: NEW_PHONE } } }), NEW_PHONE);
  for (const event of [{}, { identity: {} }, { identity: { claims: {} } }, { identity: { claims: { device_key: 42 } } }, { identity: { claims: { device_key: 'x y' } } }, { arguments: { payload: { device_key: NEW_PHONE } } }]) {
    assert.equal(callerDeviceKey(event), null);
  }
});

test('a device is new for the first day, and a newcomer only where an older device exists', () => {
  const window = RULES.security.newDeviceWindowMs;
  assert.equal(window, 24 * H);
  assert.deepEqual(deviceStanding(bothPhones(), NEW_PHONE, NOW), { known: true, established: false, newcomer: true, name: 'Tecno Spark' });
  assert.deepEqual(deviceStanding(bothPhones(), OLD_PHONE, NOW), { known: true, established: true, newcomer: false, name: 'Tecno Camon 20' });
  // Someone's very first phone, or a phone they have had for a day, is not a newcomer.
  assert.equal(deviceStanding([device(NEW_PHONE, 'Tecno Spark', 5 * 60_000)], NEW_PHONE, NOW).newcomer, false);
  assert.equal(deviceStanding([device(OLD_PHONE, 'a', 90 * 24 * H), device(NEW_PHONE, 'b', window)], NEW_PHONE, NOW).newcomer, false);
  // Two phones both set up today: nobody was here first.
  assert.equal(deviceStanding([device(OLD_PHONE, 'a', 2 * H), device(NEW_PHONE, 'b', H)], NEW_PHONE, NOW).newcomer, false);
  // A device the sign-in service does not list for this account, or no device at all, counts as new where an older
  // one exists: a stolen sign-in must never pass as the usual phone.
  assert.deepEqual(deviceStanding(bothPhones(), 'eu-west-1_unknown', NOW), { known: false, established: false, newcomer: true, name: null });
  assert.deepEqual(deviceStanding(bothPhones(), null, NOW), { known: false, established: false, newcomer: true, name: null });
  // With no older device to compare against, it still isn't.
  assert.equal(deviceStanding([device(NEW_PHONE, 'b', H)], null, NOW).newcomer, false);
});

test('Edge-ID-Takeover: a bank change from a brand-new phone is refused and the account is locked', async () => {
  const { store, cognito, client, r } = await locked();
  assert.deepEqual(r, { allowed: false, locked: true, lockedAt: new Date(NOW).toISOString(), deviceName: 'Tecno Spark', tried: 'CHANGE_PAYOUT_BANK', thisDevice: true });
  assert.equal(JSON.stringify(r).includes(NEW_PHONE), false, 'the device key is never sent to the app');
  // Payouts are held while it is locked.
  assert.equal(Date.parse(client.user.firstPayoutHoldUntil), NOW + RULES.security.takeoverPayoutHoldMs);
  // Money can't be released either.
  await assert.rejects(refuseWhileLocked('ngozi', store, ON), /ACCOUNT_LOCKED/);
  // Ngozi, on her own phone, is told what happened and that it was another phone.
  assert.deepEqual(await lockStatus('ngozi', OLD_PHONE, { store, source: ON }),
    { enabled: true, locked: true, lockedAt: new Date(NOW).toISOString(), deviceName: 'Tecno Spark', tried: 'CHANGE_PAYOUT_BANK', thisDevice: false });
  // Trying again, from either phone, is refused without a second lock.
  const again: any = await guardBankChange(client, 'ngozi', OLD_PHONE, { cognito, store, source: ON, now: NOW + H });
  assert.equal(again.allowed, false);
  assert.equal(again.lockedAt, new Date(NOW).toISOString());
  assert.equal(store.rows.size, 1);
});

test('a bank change from a device that can\'t be identified waits for her ID and a selfie, and a pass allows one change', async () => {
  for (const key of [null, 'eu-west-1_unlisted']) {
    const store = new Table(), client = account(), cognito = new SignIn(bothPhones());
    const deps = { cognito, store, source: ON, now: NOW, alert: async () => { throw new Error('no alert without a lock'); } };
    // Not locked: her own phone with device tracking broken looks just like this, so it is asked to prove who it is.
    assert.deepEqual(await guardBankChange(client, 'ngozi', key, deps), { allowed: false, locked: false, needsIdCheck: true });
    assert.equal(await readLock('ngozi', store, ON), null);
    assert.equal(client.user.firstPayoutHoldUntil, null);
    const p = provider({});
    assert.deepEqual(await proveForBankChange(client, 'ngozi', { nin: NIN, ...selfie }, face(store, p)), { status: 'VERIFIED', attemptsLeft: RULES.security.takeoverFaceTriesPerDay - 1 });
    // One change per pass.
    assert.deepEqual(await guardBankChange(client, 'ngozi', key, { ...deps, now: NOW + 60_000 }), { allowed: true });
    assert.equal((await guardBankChange(client, 'ngozi', key, { ...deps, now: NOW + 120_000 }) as any).needsIdCheck, true);
    // A pass not used in time lapses.
    await proveForBankChange(client, 'ngozi', { nin: NIN, ...selfie }, face(store, p, NOW + 180_000));
    assert.equal((await guardBankChange(client, 'ngozi', key, { ...deps, now: NOW + 180_000 + RULES.security.bankIdCheckPassMs + 1 }) as any).needsIdCheck, true);
  }
});

test('using up the day\'s ID checks from an unidentified device locks the account and tells the owner', async () => {
  const store = new Table(), client = account(), cognito = new SignIn(bothPhones());
  const alerts: any[] = [];
  const p = provider({ faceMatchScore: 0.2 });
  const deps = { ...face(store, p), alert: async (_c: any, sub: string, _u: any, lock: any) => { alerts.push([sub, lock.deviceKey]); } };
  for (let i = 1; i < RULES.security.takeoverFaceTriesPerDay; i++) {
    assert.deepEqual(await proveForBankChange(client, 'ngozi', { nin: NIN, ...selfie }, deps), { status: 'FAILED', reason: 'FACE_MISMATCH', attemptsLeft: RULES.security.takeoverFaceTriesPerDay - i });
    assert.equal(await readLock('ngozi', store, ON), null);
  }
  assert.deepEqual(await proveForBankChange(client, 'ngozi', { nin: NIN, ...selfie }, deps), { status: 'FAILED', reason: 'FACE_MISMATCH', attemptsLeft: 0, locked: true });
  assert.equal((await readLock('ngozi', store, ON))!.deviceKey, UNIDENTIFIED_DEVICE);
  assert.deepEqual(alerts, [['ngozi', UNIDENTIFIED_DEVICE]]);
  assert.ok(Date.parse(client.user.firstPayoutHoldUntil) > NOW);
  // Locked now: no more ID checks for a bank change, and no bank change.
  await assert.rejects(proveForBankChange(client, 'ngozi', { nin: NIN, ...selfie }, deps), /ACCOUNT_LOCKED/);
  assert.equal((await guardBankChange(client, 'ngozi', null, { cognito, store, source: ON, now: NOW }) as any).locked, true);
  // Only her established phone, or her face, lifts it; the unidentified one can't, and there is no device to forget.
  await assert.rejects(confirmItWasMe(client, 'ngozi', null, { password: PASSWORD }, { cognito, store, source: ON, now: NOW, checkPassword }), /USE_KNOWN_DEVICE/);
  const done = await secureAccount(client, 'ngozi', OLD_PHONE, { password: PASSWORD, newPassword: 'Fresh-start-2027' }, { cognito, store, source: ON, now: NOW, checkPassword });
  assert.equal(done.signedOut, true);
  assert.deepEqual(cognito.did('AdminForgetDeviceCommand'), []);
});

test('the ID check for a bank change is not asked while the lock is off', async () => {
  const p = provider({});
  assert.deepEqual(await proveForBankChange(account(), 'ngozi', { nin: NIN, ...selfie }, { ...face(new Table(), p), source: OFF }), { status: 'VERIFIED', reason: 'NOT_NEEDED', attemptsLeft: 0 });
  assert.deepEqual(p.calls, []);
});

test('a bank change from a phone the account has long used goes through', async () => {
  const store = new Table(), client = account();
  assert.deepEqual(await guardBankChange(client, 'ngozi', OLD_PHONE, { cognito: new SignIn(bothPhones()), store, source: ON, now: NOW }), { allowed: true });
  // A first phone, on the day the account is opened.
  assert.deepEqual(await guardBankChange(client, 'ngozi', NEW_PHONE, { cognito: new SignIn([device(NEW_PHONE, 'Tecno Spark', H)]), store, source: ON, now: NOW }), { allowed: true });
  assert.equal(store.rows.size, 0);
  assert.equal(client.user.firstPayoutHoldUntil, null);
});

test('a longer payout hold already on the account is kept, and put back as it was', async () => {
  const far = new Date(NOW + 90 * 24 * H).toISOString();
  const store = new Table(), cognito = new SignIn(bothPhones()), client = account({ firstPayoutHoldUntil: far });
  await guardBankChange(client, 'ngozi', NEW_PHONE, { cognito, store, source: ON, now: NOW });
  assert.equal(client.user.firstPayoutHoldUntil, far);
  await confirmItWasMe(client, 'ngozi', OLD_PHONE, { password: PASSWORD }, { cognito, store, source: ON, now: NOW, checkPassword });
  assert.equal(client.user.firstPayoutHoldUntil, far);
});

test('"It was me" on her own phone: the password lifts the lock and payouts resume', async () => {
  const { store, cognito, client } = await locked();
  await assert.rejects(confirmItWasMe(client, 'ngozi', OLD_PHONE, { password: 'guess' }, { cognito, store, source: ON, now: NOW, checkPassword }), /REAUTH_FAILED/);
  assert.ok(await readLock('ngozi', store, ON), 'a wrong password leaves it locked');
  assert.deepEqual(await confirmItWasMe(client, 'ngozi', OLD_PHONE, { password: PASSWORD }, { cognito, store, source: ON, now: NOW, checkPassword }), { ok: true, locked: false });
  assert.equal(await readLock('ngozi', store, ON), null);
  assert.equal(client.user.firstPayoutHoldUntil, null);
  await refuseWhileLocked('ngozi', store, ON);
});

test('the phone that set the lock off cannot lift it with the password, however correct', async () => {
  const { store, cognito, client } = await locked();
  passwords.tried.length = 0;
  for (const from of [NEW_PHONE, null, 'eu-west-1_unlisted']) {
    await assert.rejects(confirmItWasMe(client, 'ngozi', from, { password: PASSWORD }, { cognito, store, source: ON, now: NOW, checkPassword }), /USE_KNOWN_DEVICE/, String(from));
    await assert.rejects(secureAccount(client, 'ngozi', from, { password: PASSWORD, newPassword: 'Brand-new-pass-1' }, { cognito, store, source: ON, now: NOW, checkPassword }), /USE_KNOWN_DEVICE/, String(from));
  }
  // A second phone the intruder signs in on an hour later is no better.
  cognito.devices.push(device('eu-west-1_second', 'Infinix', 0));
  await assert.rejects(confirmItWasMe(client, 'ngozi', 'eu-west-1_second', { password: PASSWORD }, { cognito, store, source: ON, now: NOW + H, checkPassword }), /USE_KNOWN_DEVICE/);
  assert.deepEqual(passwords.tried, [], 'the password is not even looked at');
  assert.ok(await readLock('ngozi', store, ON));
  assert.equal(cognito.did('AdminSetUserPasswordCommand').length, 0);
});

test('"It wasn’t me": a new password, the new phone forgotten, every device signed out, and the lock lifts', async () => {
  const { store, cognito, client } = await locked();
  const deps = { cognito, store, source: ON, now: NOW, checkPassword };
  await assert.rejects(secureAccount(client, 'ngozi', OLD_PHONE, { password: PASSWORD, newPassword: 'short' }, deps), /WEAK_PASSWORD/);
  await assert.rejects(secureAccount(client, 'ngozi', OLD_PHONE, { password: PASSWORD, newPassword: 'long-but-no-capital-1' }, deps), /WEAK_PASSWORD/, 'the sign-in rule: a capital letter, a small letter and a number');
  await assert.rejects(secureAccount(client, 'ngozi', OLD_PHONE, { password: PASSWORD, newPassword: PASSWORD }, deps), /SAME_PASSWORD/);
  await assert.rejects(secureAccount(client, 'ngozi', OLD_PHONE, { password: 'guess', newPassword: 'Brand-new-pass-1' }, deps), /REAUTH_FAILED/);
  assert.equal(cognito.did('AdminSetUserPasswordCommand').length, 0);
  assert.deepEqual(await secureAccount(client, 'ngozi', OLD_PHONE, { password: PASSWORD, newPassword: 'Brand-new-pass-1' }, deps), { ok: true, locked: false, signedOut: true });
  assert.deepEqual(cognito.did('AdminSetUserPasswordCommand'), [{ UserPoolId: 'pool', Username: 'ngozi', Password: 'Brand-new-pass-1', Permanent: true }]);
  assert.deepEqual(cognito.did('AdminForgetDeviceCommand'), [{ UserPoolId: 'pool', Username: 'ngozi', DeviceKey: NEW_PHONE }]);
  assert.deepEqual(cognito.did('AdminUserGlobalSignOutCommand'), [{ UserPoolId: 'pool', Username: 'ngozi' }]);
  assert.equal(await readLock('ngozi', store, ON), null);
  assert.equal(client.user.firstPayoutHoldUntil, null);
  await assert.rejects(secureAccount(client, 'ngozi', OLD_PHONE, { password: PASSWORD, newPassword: 'Another-pass-22' }, deps), /NOT_LOCKED/);
});

/** An ID provider whose answer the test chooses. */
const provider = (answer: any) => {
  const calls: string[] = [];
  const base = { found: true, firstName: 'NGOZI', lastName: 'OKAFOR', dob: '1990-04-15', nin: NIN, faceMatchScore: PASS, livenessScore: 0.97, ref: 'r1', ...answer };
  return { calls, get: () => ({ name: 'mock', verifyNinWithSelfie: async (n: string) => { calls.push(`NIN ${n}`); return base; }, verifyBvnWithSelfie: async (b: string) => { calls.push(`BVN ${b}`); return base; } }) as any };
};
const face = (store: Table, p: ReturnType<typeof provider>, now = NOW) =>
  ({ pepper: PEPPER, readSelfie: async () => Buffer.from('jpeg'), provider: p.get, store, source: ON, now });
const selfie = { selfieKey: 'kyc/id-ngozi/selfie.jpg' };

test('on the new phone, a selfie that matches the account’s own ID lifts the lock', async () => {
  const { store, client } = await locked();
  const p = provider({});
  assert.deepEqual(await proveByFace(client, 'ngozi', { nin: NIN, ...selfie }, face(store, p)), { status: 'VERIFIED', attemptsLeft: RULES.security.takeoverFaceTriesPerDay - 1 });
  assert.deepEqual(p.calls, [`NIN ${NIN}`]);
  assert.equal(await readLock('ngozi', store, ON), null);
  assert.equal(client.user.firstPayoutHoldUntil, null);
});

test('a BVN works when it leads to the NIN the account is verified with', async () => {
  const { store, client } = await locked();
  const p = provider({});
  assert.equal((await proveByFace(client, 'ngozi', { nin: '22334455667', idType: 'BVN', ...selfie }, face(store, p)) as any).status, 'VERIFIED');
  assert.deepEqual(p.calls, ['BVN 22334455667']);
  // A BVN that leads to someone else's NIN does not.
  const second = await locked();
  const other = provider({ nin: '70999999999' });
  assert.deepEqual(await proveByFace(second.client, 'ngozi', { nin: '22334455667', idType: 'BVN', ...selfie }, face(second.store, other)),
    { status: 'FAILED', reason: 'NOT_YOUR_ID', attemptsLeft: RULES.security.takeoverFaceTriesPerDay - 1 });
  assert.ok(await readLock('ngozi', second.store, ON));
});

test('someone else’s ID, or a face that does not match, leaves it locked', async () => {
  const { store, client } = await locked();
  // Another person's NIN: refused before any paid check.
  const unused = provider({});
  assert.deepEqual(await proveByFace(client, 'ngozi', { nin: '70987654321', ...selfie }, face(store, unused)), { status: 'FAILED', reason: 'NOT_YOUR_ID', attemptsLeft: 2 });
  assert.deepEqual(unused.calls, []);
  // Ngozi's NIN, the intruder's face.
  assert.deepEqual(await proveByFace(client, 'ngozi', { nin: NIN, ...selfie }, face(store, provider({ faceMatchScore: 0.41 }))), { status: 'FAILED', reason: 'FACE_MISMATCH', attemptsLeft: 1 });
  // A photo of a photo.
  assert.deepEqual(await proveByFace(client, 'ngozi', { nin: NIN, ...selfie }, face(store, provider({ livenessScore: 0.2 }))), { status: 'FAILED', reason: 'LIVENESS_FAILED', attemptsLeft: 0 });
  assert.ok(await readLock('ngozi', store, ON));
  // That was the day's tries: no more paid checks until tomorrow.
  const spent = provider({});
  await assert.rejects(proveByFace(client, 'ngozi', { nin: NIN, ...selfie }, face(store, spent)), /TOO_MANY/);
  assert.deepEqual(spent.calls, []);
  // The next day the real Ngozi gets in.
  assert.equal((await proveByFace(client, 'ngozi', { nin: NIN, ...selfie }, face(store, provider({}), NOW + 24 * H)) as any).status, 'VERIFIED');
  assert.equal(await readLock('ngozi', store, ON), null);
});

test('a selfie must be the caller’s own upload, the number 11 digits, and the account verified', async () => {
  const { store, client } = await locked();
  const p = provider({});
  await assert.rejects(proveByFace(client, 'ngozi', { nin: NIN, selfieKey: 'kyc/id-someone-else/selfie.jpg' }, face(store, p)), /INVALID_SELFIE_KEY/);
  await assert.rejects(proveByFace(client, 'ngozi', { nin: '123', ...selfie }, face(store, p)), /INVALID_NIN/);
  const unverified = account({ kycTier: 'PHONE' });
  await assert.rejects(proveByFace(unverified, 'ngozi', { nin: NIN, ...selfie }, face(store, p)), /NEEDS_SUPPORT/);
  assert.deepEqual(p.calls, []);
  // An account that isn't locked has nothing to prove, and no paid check is made.
  const open = new Table();
  assert.deepEqual(await proveByFace(client, 'ngozi', { nin: NIN, ...selfie }, face(open, p)), { status: 'VERIFIED', reason: 'NOT_LOCKED', attemptsLeft: 0 });
  assert.deepEqual(p.calls, []);
});

/** Ngozi's account with an activity list, for the new sign-in alert. */
function withActivity(over: any = {}) {
  const c: any = account({ phoneNumber: '+2348031234567', ...over });
  const rows = new Map<string, any>();
  c.models.Activity = {
    get: async ({ id }: any) => ({ data: rows.get(id) ?? null }),
    create: async (row: any) => {
      if (rows.has(row.id)) return { errors: [{ errorType: 'DynamoDB:ConditionalCheckFailedException' }] };
      rows.set(row.id, row); return { data: row };
    },
  };
  return { c, rows };
}

test('Alerts-Map: a sign-in on a new phone tells the owner once, by push and by text', async () => {
  const { c, rows } = withActivity(), texts: string[] = [];
  const deps = { cognito: new SignIn(bothPhones()), source: ON, now: NOW, sms: async (_p: string, t: string) => { texts.push(t); } };
  assert.deepEqual(await signInAlert(c, 'ngozi', NEW_PHONE, deps), { alerted: true });
  const [row] = [...rows.values()];
  assert.equal(row.heading, 'New sign-in on another phone');
  assert.match(row.supportingText, /on a new phone \(Tecno Spark\)/);
  assert.match(row.supportingText, /never ask for your PIN or a code/);
  assert.equal(row.entityId, SIGN_IN_ALERT_TARGET);
  assert.equal(texts.length, 1);
  assert.ok(texts[0].startsWith('Cleer: Someone signed in'));
  assert.doesNotMatch(row.id, new RegExp(NEW_PHONE), 'the device key is never stored in the alert');
  // Signing in again on the same phone: no second alert and no second text.
  assert.deepEqual(await signInAlert(c, 'ngozi', NEW_PHONE, deps), { alerted: false });
  assert.equal(rows.size, 1); assert.equal(texts.length, 1);
});

test('no sign-in alert for the usual phone, a first phone, or with the switch off', async () => {
  const quiet = async (devices: any[], key: string | null, source: any = ON) => {
    const { c, rows } = withActivity();
    const r = await signInAlert(c, 'ngozi', key, { cognito: new SignIn(devices), source, now: NOW, sms: async () => { throw new Error('no text expected'); } });
    assert.deepEqual(r, { alerted: false }); assert.equal(rows.size, 0);
  };
  await quiet(bothPhones(), OLD_PHONE);                                        // the phone she has used for months
  await quiet([device(NEW_PHONE, 'Tecno Spark', 5 * 60_000)], NEW_PHONE);      // a brand-new account's only phone
  await quiet(bothPhones(), NEW_PHONE, OFF);                                   // the switch is off
});

test('a sign-in on a device that can\'t be identified alerts the owner, once a day', async () => {
  const { c, rows } = withActivity(), texts: string[] = [];
  const deps = (now: number) => ({ cognito: new SignIn(bothPhones()), store: new Table(), source: ON, now, sms: async (_p: string, t: string) => { texts.push(t); } });
  assert.deepEqual(await signInAlert(c, 'ngozi', null, deps(NOW)), { alerted: true });
  assert.deepEqual(await signInAlert(c, 'ngozi', null, deps(NOW + H)), { alerted: false });
  assert.deepEqual(await signInAlert(c, 'ngozi', 'eu-west-1_unlisted', deps(NOW + H)), { alerted: true });
  assert.deepEqual(await signInAlert(c, 'ngozi', null, deps(NOW + 25 * H)), { alerted: true });
  assert.equal(rows.size, 3); assert.equal(texts.length, 3);
});

test('a phone the sign-in service gives no name is named in the alert by the label it sent at sign-in', async () => {
  const { c, rows } = withActivity(), store = new Table();
  const nameless = [device(OLD_PHONE, 'Tecno Camon 20', 90 * 24 * H), { DeviceKey: NEW_PHONE, DeviceCreateDate: new Date(NOW - 60_000) }];
  await saveDeviceLabel('ngozi', NEW_PHONE, 'iPhone 15 · iOS 27.2', { store, source: ON, now: NOW });
  assert.deepEqual(await signInAlert(c, 'ngozi', NEW_PHONE, { cognito: new SignIn(nameless), store, source: ON, now: NOW, sms: async () => undefined }), { alerted: true });
  assert.match([...rows.values()][0].supportingText, /on a new phone \(iPhone 15 · iOS 27\.2\)/);
});

test('a sign-in alert that fails never fails the sign-in', async () => {
  const { c } = withActivity();
  const broken = { send: async () => { throw new Error('cognito down'); } };
  const logged: string[] = [], err = console.error;
  console.error = (m: any) => { logged.push(String(m)); };
  try { assert.deepEqual(await signInAlert(c, 'ngozi', NEW_PHONE, { cognito: broken, source: ON, now: NOW }), { alerted: false }); }
  finally { console.error = err; }
  assert.ok(logged.some(l => l.includes('SIGN_IN_ALERT_FAILED')));
  assert.equal(signInAlertText(null).body.includes('a new phone.') || signInAlertText(null).body.includes('on a new phone'), true);
});
