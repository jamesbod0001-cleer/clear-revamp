import { createHash } from 'node:crypto';
import { AdminForgetDeviceCommand, AdminSetUserPasswordCommand, AdminUserGlobalSignOutCommand, CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DeleteCommand, DynamoDBDocumentClient, GetCommand, PutCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { fail } from './auth.utils';
import { canonicalNin, identityEvidenceRejection } from './identity-policy';
import { hmac } from './limits';
import { SELFIE_MATCH_THRESHOLD } from './providers/dojah';
import type { IdentityProvider } from './providers/identity-provider';
import { RULES } from './rules';
import { createActivityRecord } from './activity.utils';
import { sendCodeSms } from './otp-sms';
import { devicesOf, labelOf, usernameOf, type Device } from './device-labels';

/**
 * Edge-ID-Takeover, "We locked your account to protect it". Off unless TAKEOVER_LOCK_ENABLED is 'true'.
 *
 * The takeover this stops: someone gets into an account from a phone it has never been used on and at once changes
 * the payout bank to their own. When a bank change is asked for from a device that first signed in within
 * RULES.security.newDeviceWindowMs, on an account that already has an older device, the change is refused and the
 * account is locked: no bank change, no release, and payouts are held. A new bank already waits an hour before
 * its first payout (new-bank-hold.ts); the lock is what tells the owner and gives them the way to shut the door.
 *
 * Who can lift it:
 *   - On a device the account has used for longer than the window: "It was me" with the password, or "It wasn't
 *     me", which sets a new password, signs every device out and forgets the new one.
 *   - On the new device itself, or any other recent one, the password is not enough (whoever got in has it): only
 *     a selfie that matches the ID this account is verified with lifts the lock (proveByFace).
 *
 * The device is the one named in the caller's sign-in token (`device_key`), which the app cannot choose. A device the
 * token doesn't name, or one the sign-in service doesn't list for this account (forgotten, or never confirmed), never
 * passes as the usual phone: that is what a stolen sign-in on another phone looks like. But it is also what a failure
 * of device tracking looks like on the owner's own phone, so instead of locking at once the change waits for the
 * account's own ID and a selfie (proveForBankChange). A pass allows one change for RULES.security.bankIdCheckPassMs;
 * using up the day's tries without one locks the account, as a new phone would.
 *
 * The lock is one row beside the other security records (ACCOUNT_SECURITY_TABLE). It does not expire by itself.
 *
 * The app asks first (bankChangeGuard) so it can show the lock or the ID check, but the answer is not the app's to
 * act on: the server asks the same question again where a payout bank is actually added (enforceBankChange, in
 * client-write addPayoutAccount), and refuses while the account is locked wherever a deal's payout account is moved.
 * An app that skips the question meets the same refusal and, from a new phone, the same lock.
 */
type Source = Record<string, string | undefined>;
type Sender = { send: (command: any) => Promise<any> };
/** `alert` tells the owner their account was locked (Alerts-Map). Tests pass their own. */
type Deps = { cognito: Sender; store?: Sender; source?: Source; now?: number; alert?: (client: any, sub: string, user: any, lock: SecurityLock) => Promise<void> };

/** The words the owner gets, by push and by text to the account's own number. */
export function lockAlertText(lock: Pick<SecurityLock, 'deviceName'>) {
  const device = lock.deviceName ? `a new phone (${lock.deviceName})` : 'a new phone';
  return {
    heading: 'We locked your account to keep it safe',
    body: `Someone on ${device} tried to change your payout bank, so we stopped it and paused your payouts. If it was you, open Cleer and confirm. If it wasn't, open Cleer on your usual phone and secure your account. Cleer will never ask for your PIN or a code.`,
  };
}

/**
 * Alerts-Map: "We locked your account to keep it safe". In the app's activity (so every signed-in phone gets the push)
 * and by text to the account's own verified number, which the phone that set the lock off may not have. A failed
 * message never undoes the lock.
 */
async function alertOwner(client: any, sub: string, user: any, lock: SecurityLock) {
  const { heading, body } = lockAlertText(lock);
  await createActivityRecord(client, sub, 'PAYMENT', heading, body, LOCK_ALERT_TARGET).catch(() => undefined);
  const phone = typeof user?.phoneNumber === 'string' && /^\+[1-9]\d{9,14}$/.test(user.phoneNumber) ? user.phoneNumber : null;
  if (phone) await sendCodeSms(phone, `Cleer: ${body}`).catch(() => undefined);
}
/** The activity's target: the app opens the account lock screen from it. */
export const LOCK_ALERT_TARGET = 'account-lock';

/** The account security table and the sign-in service. Tests put their own here. */
export const lockServices: { store: Sender; cognito: () => Sender } = {
  store: DynamoDBDocumentClient.from(new DynamoDBClient({})),
  cognito: () => new CognitoIdentityProviderClient({}),
};
const key = (sub: string) => ({ id: `LOCK#${sub}` });
/** The ID check asked of a phone that can't be identified: tries today, and until when a pass allows a bank change. */
const idCheckKey = (sub: string) => ({ id: `IDCHECK#${sub}` });
type IdCheck = { faceTries?: number; faceTriesDay?: number; passedUntil?: number };
const DAY_MS = 86_400_000;

export const takeoverLockEnabled = (source: Source = process.env) => source.TAKEOVER_LOCK_ENABLED === 'true';

export type SecurityLock = {
  lockedAt: number; tried: 'CHANGE_PAYOUT_BANK'; deviceKey: string; deviceName: string | null;
  /** What the seller's payout hold was before the lock, put back when it lifts. */
  payoutHoldBefore: string | null;
  faceTries?: number; faceTriesDay?: number;
};

/** The device the caller is signed in on, from their sign-in token. Null when the token names none. */
export function callerDeviceKey(event: any): string | null {
  const value = event?.identity?.claims?.device_key;
  return typeof value === 'string' && /^[\w-]{1,55}$/.test(value) ? value : null;
}

/** The lock on this account, or null. Always null while the feature is off. */
export async function readLock(sub: string, store: Sender = lockServices.store, source: Source = process.env): Promise<SecurityLock | null> {
  const table = source.ACCOUNT_SECURITY_TABLE;
  if (!takeoverLockEnabled(source) || !table || !sub) return null;
  const { Item } = await store.send(new GetCommand({ TableName: table, Key: key(sub), ConsistentRead: true }));
  return Item && Number(Item.lockedAt) > 0 ? (Item as SecurityLock) : null;
}

/** What the app shows of a lock: when, on what device, what was tried. Never the device key. */
export function lockView(lock: SecurityLock | null, deviceKey: string | null) {
  if (!lock) return { locked: false };
  return {
    locked: true, lockedAt: new Date(lock.lockedAt).toISOString(), deviceName: lock.deviceName, tried: lock.tried,
    // The phone asking is the one that set the lock off, or cannot be told apart from it.
    thisDevice: !deviceKey || deviceKey === lock.deviceKey,
  };
}

const createdMs = (d: Device) => +new Date(d.DeviceCreateDate as any);
const deviceName = (d: Device | undefined) => d?.DeviceAttributes?.find(a => a.Name === 'device_name')?.Value?.slice(0, 80) || null;

/** Stands in for the device key on a lock set off by a device that couldn't be identified. Never a real key. */
export const UNIDENTIFIED_DEVICE = 'UNIDENTIFIED';

/** A device counts as established once the account has used it for longer than the window. */
export function deviceStanding(devices: Device[], deviceKey: string | null, nowMs: number, windowMs: number = RULES.security.newDeviceWindowMs) {
  const current = deviceKey ? devices.find(d => d.DeviceKey === deviceKey) : undefined;
  const old = (d: Device) => Number.isFinite(createdMs(d)) && createdMs(d) <= nowMs - windowMs;
  const established = !!current && old(current);
  // New to an account that someone else has been using: the case the lock is for. A first phone, or an account
  // whose every device is recent, is not it. A device that can't be found among the account's own counts as new.
  const olderElsewhere = devices.some(d => d.DeviceKey !== deviceKey && old(d));
  const newcomer = olderElsewhere && (current ? Number.isFinite(createdMs(current)) && !established : true);
  return { known: !!current, established, newcomer, name: deviceName(current) };
}

/**
 * Asked by the app before a payout bank is added or replaced. `allowed: false` comes with the lock to show. An
 * account with no older device is allowed: the 24-hour wait on a new bank still applies to it. A known device that is
 * new to the account is locked. A device that can't be identified, on an account that has an older one, is asked for
 * the account's ID and a selfie first (`needsIdCheck`); a pass in the last RULES.security.bankIdCheckPassMs allows
 * this one change. `consume: false` only asks: the pass is left for the change itself to use up (enforceBankChange).
 */
export async function guardBankChange(client: any, sub: string, deviceKey: string | null, deps: Deps & { consume?: boolean }) {
  const source = deps.source ?? process.env, store = deps.store ?? lockServices.store, now = deps.now ?? Date.now();
  if (!takeoverLockEnabled(source) || !source.ACCOUNT_SECURITY_TABLE) return { allowed: true };
  const existing = await readLock(sub, store, source);
  if (existing) return { allowed: false, ...lockView(existing, deviceKey) };
  const username = await usernameOf(sub, deps.cognito, source);
  if (!username) return { allowed: true };
  const standing = deviceStanding(await devicesOf(username, deps.cognito, source), deviceKey, now);
  if (!standing.newcomer) return { allowed: true };
  if (!standing.known) {
    const { Item } = await store.send(new GetCommand({ TableName: source.ACCOUNT_SECURITY_TABLE, Key: idCheckKey(sub), ConsistentRead: true }));
    const passedUntil = Number((Item as IdCheck | undefined)?.passedUntil);
    if (passedUntil > now && deps.consume === false) return { allowed: true };
    if (passedUntil > now) {
      // One change per pass: the pass is used up here, and only once even if two requests race.
      try {
        await store.send(new UpdateCommand({ TableName: source.ACCOUNT_SECURITY_TABLE, Key: idCheckKey(sub), UpdateExpression: 'REMOVE passedUntil',
          ConditionExpression: 'passedUntil = :p', ExpressionAttributeValues: { ':p': passedUntil } }));
        return { allowed: true };
      } catch (error: any) {
        if (error?.name !== 'ConditionalCheckFailedException') throw error;
      }
    }
    return { allowed: false, locked: false, needsIdCheck: true };
  }
  const name = standing.name ?? await labelOf(sub, deviceKey, { store, source });
  return { allowed: false, ...lockView(await placeLock(client, sub, deviceKey ?? UNIDENTIFIED_DEVICE, name, { ...deps, store, source, now }), deviceKey) };
}

/**
 * The bank-change question asked by the server where a payout bank is added, so the answer holds whatever the app
 * does: refused while locked, a new phone locks the account, and a phone that can't be identified needs the ID check
 * (whose pass this uses up). Nothing is asked while the lock is switched off.
 */
export async function enforceBankChange(client: any, sub: string, deviceKey: string | null, deps: Partial<Deps> = {}) {
  const answer: any = await guardBankChange(client, sub, deviceKey, { ...deps, cognito: deps.cognito ?? lockServices.cognito(), consume: true });
  if (answer.allowed) return;
  if (answer.needsIdCheck) fail('ID_CHECK_REQUIRED', 'Confirm it’s you with your ID and a selfie first, then try again.');
  fail('ACCOUNT_LOCKED', 'Your account is locked for safety. Open Cleer and unlock it first.');
}

/** Locks the account against a bank change tried from `deviceKey`, holds payouts and tells the owner. The lock already
 * there wins a race. */
async function placeLock(client: any, sub: string, deviceKey: string, name: string | null,
  deps: { store: Sender; source: Source; now: number; alert?: Deps['alert'] }): Promise<SecurityLock> {
  const { store, source, now } = deps;
  const user = (await client.models.User.get({ id: sub })).data;
  const lock: SecurityLock = { lockedAt: now, tried: 'CHANGE_PAYOUT_BANK', deviceKey, deviceName: name, payoutHoldBefore: user?.firstPayoutHoldUntil ?? null };
  try {
    await store.send(new PutCommand({ TableName: source.ACCOUNT_SECURITY_TABLE, Item: { ...key(sub), ...lock }, ConditionExpression: 'attribute_not_exists(id)' }));
  } catch (error: any) {
    if (error?.name !== 'ConditionalCheckFailedException') throw error;
    return (await readLock(sub, store, source)) ?? lock;
  }
  // Payouts wait until the lock lifts. A later hold already on the account is kept.
  const until = now + RULES.security.takeoverPayoutHoldMs;
  if (!(Date.parse(user?.firstPayoutHoldUntil ?? '') >= until)) await client.models.User.update({ id: sub, firstPayoutHoldUntil: new Date(until).toISOString() });
  await (deps.alert ?? alertOwner)(client, sub, user, lock).catch(() => undefined);
  return lock;
}

/** The activity's target for a new sign-in: the app opens the signed-in devices page from it. */
export const SIGN_IN_ALERT_TARGET = 'account-devices';

/** Alerts-Map "New sign-in on another phone · Was this you?": the words, by push and by text to the account's number. */
export function signInAlertText(deviceName: string | null) {
  const device = deviceName ? `a new phone (${deviceName})` : 'a new phone';
  return {
    heading: 'New sign-in on another phone',
    body: `Someone signed in to your Cleer account on ${device}. If it was you, you don't need to do anything. If it wasn't, open Cleer on your usual phone, check your devices and change your password. Cleer will never ask for your PIN or a code.`,
  };
}

/**
 * Called by the app right after a sign-in. When the phone it was made on is new to an account that already has an
 * older phone (the same test as the lock, deviceStanding), the owner is told once per phone: the activity's fixed id
 * makes a repeat a no-op, and the text goes only with the first. Under the lock's switch, because it trusts the same
 * device record. Never throws: a sign-in never fails because an alert couldn't be sent.
 */
export async function signInAlert(client: any, sub: string, deviceKey: string | null, deps: Pick<Deps, 'cognito' | 'source' | 'now' | 'store'> & { sms?: (phone: string, text: string) => Promise<unknown> }) {
  const source = deps.source ?? process.env, now = deps.now ?? Date.now();
  try {
    if (!takeoverLockEnabled(source) || !sub) return { alerted: false };
    const username = await usernameOf(sub, deps.cognito, source);
    if (!username) return { alerted: false };
    const standing = deviceStanding(await devicesOf(username, deps.cognito, source), deviceKey, now);
    if (!standing.newcomer) return { alerted: false };
    // Once per phone; a phone that can't be identified can't be told apart from the next, so once a day for those.
    const which = deviceKey ?? `${UNIDENTIFIED_DEVICE}:${Math.floor(now / DAY_MS)}`;
    const id = `signin-${createHash('sha256').update(`${sub}:${which}`).digest('hex').slice(0, 32)}`;
    if ((await client.models.Activity.get({ id })).data) return { alerted: false };
    const { heading, body } = signInAlertText(standing.name ?? await labelOf(sub, deviceKey, { store: deps.store, source }));
    const made = await createActivityRecord(client, sub, 'PAYMENT', heading, body, SIGN_IN_ALERT_TARGET, undefined, undefined, id);
    if (!made) return { alerted: false };
    const user = (await client.models.User.get({ id: sub })).data;
    const phone = typeof user?.phoneNumber === 'string' && /^\+[1-9]\d{9,14}$/.test(user.phoneNumber) ? user.phoneNumber : null;
    if (phone) await (deps.sms ?? sendCodeSms)(phone, `Cleer: ${body}`).catch(() => undefined);
    return { alerted: true };
  } catch (e) {
    console.error(JSON.stringify({ level: 'ERROR', message: 'SIGN_IN_ALERT_FAILED', error: String((e as Error)?.message ?? e).slice(0, 200) }));
    return { alerted: false };
  }
}

/** What the app asks on opening: is this account locked, and is this the phone that set it off. */
export async function lockStatus(sub: string, deviceKey: string | null, deps: Pick<Deps, 'store' | 'source'> = {}) {
  const source = deps.source ?? process.env;
  return { enabled: takeoverLockEnabled(source), ...lockView(await readLock(sub, deps.store ?? lockServices.store, source), deviceKey) };
}

/** Refuses with a plain sentence while the account is locked. Used where money would move. */
export async function refuseWhileLocked(sub: string, store: Sender = lockServices.store, source: Source = process.env) {
  if (await readLock(sub, store, source)) fail('ACCOUNT_LOCKED', 'Your account is locked for safety. Open Cleer and unlock it first.');
}

async function lift(client: any, sub: string, lock: SecurityLock, store: Sender, source: Source) {
  // Put the payout hold back as it was. One that has since passed is simply cleared.
  await client.models.User.update({ id: sub, firstPayoutHoldUntil: lock.payoutHoldBefore });
  await store.send(new DeleteCommand({ TableName: source.ACCOUNT_SECURITY_TABLE, Key: key(sub) }));
}

/** The caller must be on a device the account has used for longer than the window. */
async function requireEstablishedDevice(sub: string, deviceKey: string | null, lock: SecurityLock, deps: Deps) {
  const source = deps.source ?? process.env;
  const username = await usernameOf(sub, deps.cognito, source);
  const refuse = () => fail('USE_KNOWN_DEVICE', 'Use a phone you have used Cleer on before, or prove it’s you with your ID and a selfie.');
  if (!username || !deviceKey || deviceKey === lock.deviceKey) refuse();
  if (!deviceStanding(await devicesOf(username!, deps.cognito, source), deviceKey, deps.now ?? Date.now()).established) refuse();
  return username!;
}

/** "It was me", on an established device: the password lifts the lock. */
export async function confirmItWasMe(client: any, sub: string, deviceKey: string | null, input: { password?: unknown; totp?: unknown },
  deps: Deps & { checkPassword: (sub: string, input: { password?: unknown; totp?: unknown }) => Promise<unknown> }) {
  const source = deps.source ?? process.env, store = deps.store ?? lockServices.store;
  const lock = await readLock(sub, store, source);
  if (!lock) return { ok: true, locked: false };
  await requireEstablishedDevice(sub, deviceKey, lock, deps);
  await deps.checkPassword(sub, input);
  await lift(client, sub, lock, store, source);
  return { ok: true, locked: false };
}

const WEAK_PASSWORD = 'Choose a password of at least 8 characters with a capital letter, a small letter and a number.';

/**
 * "It wasn't me: secure my account", on an established device: a new password is set, the new device is forgotten,
 * every device is signed out, and the lock lifts. The owner then signs in again with the new password.
 */
export async function secureAccount(client: any, sub: string, deviceKey: string | null, input: { password?: unknown; totp?: unknown; newPassword?: unknown },
  deps: Deps & { checkPassword: (sub: string, input: { password?: unknown; totp?: unknown }) => Promise<unknown> }) {
  const source = deps.source ?? process.env, store = deps.store ?? lockServices.store;
  const lock = await readLock(sub, store, source);
  if (!lock) fail('NOT_LOCKED', 'Your account isn’t locked.');
  const next = input.newPassword;
  // The sign-in service's own rule (backend.ts passwordPolicy), checked first so nothing is half done when it is not met.
  if (typeof next !== 'string' || next.length < 8 || next.length > 256 || !/[A-Z]/.test(next) || !/[a-z]/.test(next) || !/[0-9]/.test(next)) fail('WEAK_PASSWORD', WEAK_PASSWORD);
  if (next === input.password) fail('SAME_PASSWORD', 'Choose a password you have not used on this account.');
  const username = await requireEstablishedDevice(sub, deviceKey, lock!, deps);
  await deps.checkPassword(sub, input);
  const pool = { UserPoolId: source.USER_POOL_ID!, Username: username };
  try {
    await deps.cognito.send(new AdminSetUserPasswordCommand({ ...pool, Password: next as string, Permanent: true }));
  } catch (error: any) {
    if (error?.name === 'InvalidPasswordException') fail('WEAK_PASSWORD', WEAK_PASSWORD);
    throw error;
  }
  if (lock!.deviceKey !== UNIDENTIFIED_DEVICE) {
    try {
      await deps.cognito.send(new AdminForgetDeviceCommand({ ...pool, DeviceKey: lock!.deviceKey }));
    } catch (error: any) {
      if (error?.name !== 'ResourceNotFoundException') throw error; // already gone
    }
  }
  await deps.cognito.send(new AdminUserGlobalSignOutCommand(pool));
  await lift(client, sub, lock!, store, source);
  return { ok: true, locked: false, signedOut: true };
}

/**
 * "It was me", on the new device or any recent one: the person enters the NIN or BVN this account is verified with
 * and takes a selfie. The lock lifts only when the ID is this account's and the face clearly matches it. A few
 * tries a day (RULES.security.takeoverFaceTriesPerDay), since each one is a paid check.
 */
type FaceInput = { nin: string; selfieKey: string; idType?: string | null };
type FaceDeps = { pepper: string; previousPepper?: string; readSelfie: (key: string) => Promise<Buffer>; provider: () => Promise<IdentityProvider> | IdentityProvider; store?: Sender; source?: Source; now?: number };

export async function proveByFace(client: any, sub: string, input: FaceInput, deps: FaceDeps) {
  const source = deps.source ?? process.env, store = deps.store ?? lockServices.store, now = deps.now ?? Date.now();
  const lock = await readLock(sub, store, source);
  if (!lock) return { status: 'VERIFIED', reason: 'NOT_LOCKED', attemptsLeft: 0 };
  const result = await faceCheck(client, sub, input, deps, now, lock,
    tries => store.send(new PutCommand({ TableName: source.ACCOUNT_SECURITY_TABLE, Item: { ...key(sub), ...lock, ...tries } })));
  if (!result.passed) return { status: 'FAILED', reason: result.reason, attemptsLeft: result.left };
  await lift(client, sub, lock, store, source);
  return { status: 'VERIFIED', attemptsLeft: result.left };
}

/**
 * The account's own ID and a selfie, asked before a payout bank change from a phone the server can't identify
 * (guardBankChange's `needsIdCheck`). A pass lets one change through for RULES.security.bankIdCheckPassMs. Using up
 * the day's tries without a pass locks the account, as a bank change from a new phone does, and tells the owner.
 */
export async function proveForBankChange(client: any, sub: string, input: FaceInput, deps: FaceDeps & { alert?: Deps['alert'] }) {
  const source = deps.source ?? process.env, store = deps.store ?? lockServices.store, now = deps.now ?? Date.now();
  if (!takeoverLockEnabled(source) || !source.ACCOUNT_SECURITY_TABLE) return { status: 'VERIFIED', reason: 'NOT_NEEDED', attemptsLeft: 0 };
  if (await readLock(sub, store, source)) fail('ACCOUNT_LOCKED', 'Your account is locked for safety. Open Cleer and unlock it first.');
  const { Item } = await store.send(new GetCommand({ TableName: source.ACCOUNT_SECURITY_TABLE, Key: idCheckKey(sub), ConsistentRead: true }));
  const save = (row: IdCheck) => store.send(new PutCommand({ TableName: source.ACCOUNT_SECURITY_TABLE, Item: { ...idCheckKey(sub), ...row } }));
  const result = await faceCheck(client, sub, input, deps, now, (Item ?? {}) as IdCheck, save);
  if (result.passed) {
    await save({ ...result.tries, passedUntil: now + RULES.security.bankIdCheckPassMs });
    return { status: 'VERIFIED', attemptsLeft: result.left };
  }
  if (result.left <= 0) {
    await placeLock(client, sub, UNIDENTIFIED_DEVICE, null, { store, source, now, alert: deps.alert });
    return { status: 'FAILED', reason: result.reason, attemptsLeft: 0, locked: true };
  }
  return { status: 'FAILED', reason: result.reason, attemptsLeft: result.left };
}

/** The account's own NIN or BVN and a selfie that clearly matches it. A few tries a day, since each is a paid check;
 * `record` saves the try before the check is made. */
async function faceCheck(client: any, sub: string, input: FaceInput, deps: FaceDeps, now: number,
  prior: { faceTries?: number; faceTriesDay?: number }, record: (tries: { faceTries: number; faceTriesDay: number }) => Promise<unknown>,
): Promise<{ passed: true; left: number; tries: { faceTries: number; faceTriesDay: number } } | { passed: false; left: number; reason: string }> {
  const idType = input.idType === 'BVN' ? 'BVN' : 'NIN';
  const identifier = String(input.nin ?? '').trim();
  if (!/^\d{11}$/.test(identifier)) fail(idType === 'BVN' ? 'INVALID_BVN' : 'INVALID_NIN', `${idType} must be 11 digits.`);
  const user = (await client.models.User.get({ id: sub })).data;
  if (!user || !['NIN', 'BUSINESS'].includes(user.kycTier)) fail('NEEDS_SUPPORT', 'This account has no verified ID to check against. Contact Cleer Support.');
  if (!user.identityId || !String(input.selfieKey ?? '').startsWith(`kyc/${user.identityId}/`)) fail('INVALID_SELFIE_KEY');

  const day = Math.floor(now / DAY_MS);
  const used = prior.faceTriesDay === day ? prior.faceTries ?? 0 : 0;
  const allowed = RULES.security.takeoverFaceTriesPerDay;
  if (used >= allowed) fail('TOO_MANY', 'You have tried a few times today. Try again tomorrow, or contact Cleer Support.');
  const left = allowed - used - 1;
  const tries = { faceTries: used + 1, faceTriesDay: day };
  await record(tries);
  const failed = (reason: string) => ({ passed: false as const, reason, left });

  const mine = async (value: string) => {
    for (const hash of [hmac(value, deps.pepper), deps.previousPepper ? hmac(value, deps.previousPepper) : null]) {
      if (!hash) continue;
      const claim = await client.models.IdentityClaim.get({ id: hash });
      if (claim.errors?.length) throw new Error('IdentityClaim lookup failed');
      if (claim.data?.userId === sub) return true;
    }
    return false;
  };
  // A NIN can be checked against this account before the paid lookup; a BVN is known only by the NIN it leads to.
  if (idType === 'NIN' && !(await mine(identifier))) return failed('NOT_YOUR_ID');
  const selfie = await deps.readSelfie(input.selfieKey);
  if (!selfie.length || selfie.length > 5 * 1024 * 1024) fail('IDENTITY_BAD_INPUT', 'Take a smaller, clear selfie and try again.');
  const provider = await deps.provider();
  const evidence = idType === 'BVN' ? await provider.verifyBvnWithSelfie(identifier, selfie) : await provider.verifyNinWithSelfie(identifier, selfie);
  if (evidence.captureRejection) return failed(evidence.captureRejection);
  // This NIN is already verified on this account, so "not found" is the selfie service failing, not a wrong number
  // (Dojah has answered 404 for numbers its dashboard shows as found).
  if (!evidence.found && idType === 'NIN') fail('NEEDS_SUPPORT', 'We couldn’t compare your selfie with your ID just now. Contact Cleer Support and we’ll unlock your account after a quick check.');
  if (!evidence.found) return failed(`${idType}_NOT_FOUND`);
  const rejection = identityEvidenceRejection(evidence);
  if (rejection) return failed(rejection);
  const canonical = canonicalNin(idType, identifier, evidence);
  if (!(await mine(canonical))) return failed('NOT_YOUR_ID');
  if ((evidence.faceMatchScore ?? 0) < SELFIE_MATCH_THRESHOLD / 100 || evidence.faceMatch === false) return failed('FACE_MISMATCH');
  return { passed: true, left, tries };
}
