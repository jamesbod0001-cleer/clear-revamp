import { randomBytes, scryptSync, timingSafeEqual } from 'node:crypto';
import { fail } from './auth.utils';
import { requireReleaseAuthentication } from './release-auth';

/** A six-digit Cleer PIN guards every money action. Five wrong tries start a lockout, with longer waits for repeated failures. */
export const PIN_MAX_ATTEMPTS = 5;
export const PIN_LOCK_MS = 30 * 60_000;

const WEAK = new Set(['012345', '123456', '234567', '345678', '456789', '567890', '987654', '876543', '765432', '654321', '543210', '121212', '123123', '112233', '696969']);
/** Rejects the PINs people guess first: repeats, simple runs and a few common patterns. */
export function pinFormatError(pin: unknown): string | null {
  if (typeof pin !== 'string' || !/^\d{6}$/.test(pin)) return 'PIN_INVALID';
  if (/^(\d)\1{5}$/.test(pin) || WEAK.has(pin)) return 'PIN_TOO_WEAK';
  return null;
}

/** scrypt with a random salt per PIN. An optional server-side pepper (PIN_PEPPER) adds protection if the table ever leaks. */
export function hashPin(pin: string, pepper = '', salt = randomBytes(16).toString('hex')) {
  return `p1:${salt}:${scryptSync(`${pepper}:${pin}`, salt, 32, { N: 16384, r: 8, p: 1 }).toString('hex')}`;
}
export function pinMatches(pin: string, stored: string | null | undefined, pepper = '') {
  const parts = stored?.split(':');
  if (!parts || parts.length !== 3 || parts[0] !== 'p1' || typeof pin !== 'string' || pin.length > 12) return false;
  const expected = Buffer.from(hashPin(pin, pepper, parts[1]));
  const actual = Buffer.from(stored!);
  return expected.length === actual.length && timingSafeEqual(expected, actual);
}

const sameField = (field: string, value: unknown) => value == null
  ? { or: [{ [field]: { attributeExists: false } }, { [field]: { attributeType: '_null' } }] }
  : { [field]: { eq: value } };

/** Conditional on the exact hash, count and lock we read, so parallel guesses can't dodge the limit. */
async function writePin(client: any, row: any, patch: any) {
  const result = await client.graphql({
    query: 'mutation ChangePin($input: UpdateUserPinInput!, $condition: ModelUserPinConditionInput) { updateUserPin(input: $input, condition: $condition) { id } }',
    variables: { input: { id: row.id, ...patch }, condition: { and: [{ hash: { eq: row.hash } }, sameField('attempts', row.attempts), sameField('lockedUntil', row.lockedUntil)] } },
  });
  return !result.errors?.length && !!result.data?.updateUserPin?.id;
}

export type PinCheck = { status: 'OK' | 'WRONG' | 'LOCKED' | 'NOT_SET'; attemptsLeft?: number };

export async function checkPin(client: any, userId: string, pin: unknown, pepper = '', now = Date.now()): Promise<PinCheck> {
  for (let retry = 0; retry < PIN_MAX_ATTEMPTS + 2; retry++) {
    const result = await client.models.UserPin.get({ id: userId });
    if (result.errors?.length) throw new Error('Could not read PIN');
    const row = result.data;
    if (!row?.hash) return { status: 'NOT_SET' };
    const attempts = row.attempts ?? 0;
    if (row.lockedUntil && Date.parse(row.lockedUntil) > now) return { status: 'LOCKED', attemptsLeft: 0 };
    if (typeof pin === 'string' && pinMatches(pin, row.hash, pepper)) {
      if (attempts > 0 && !await writePin(client, row, { attempts: 0, lockedUntil: null })) continue;
      return { status: 'OK' };
    }
    const next = attempts + 1;
    const locked = next % PIN_MAX_ATTEMPTS === 0;
    const locks = Math.floor(next / PIN_MAX_ATTEMPTS);
    const duration = Math.min(24 * 60 * 60_000, PIN_LOCK_MS * (2 ** Math.max(0, locks - 1)));
    if (await writePin(client, row, { attempts: next, ...(locked ? { lockedUntil: new Date(now + duration).toISOString() } : {}) })) {
      return locked ? { status: 'LOCKED', attemptsLeft: 0 } : { status: 'WRONG', attemptsLeft: PIN_MAX_ATTEMPTS - (next % PIN_MAX_ATTEMPTS) };
    }
  }
  return { status: 'LOCKED', attemptsLeft: 0 };
}

const refuseCheck = (c: PinCheck) => {
  if (c.status === 'LOCKED') fail('PIN_LOCKED', 'Too many wrong PINs. Wait before trying again, or contact Cleer Support.');
  if (c.status === 'WRONG') fail('PIN_WRONG', `That PIN is not correct. ${c.attemptsLeft} ${c.attemptsLeft === 1 ? 'try' : 'tries'} left.`);
};

/** First PIN needs only the new value (the user has just signed in). Changing it needs the current PIN. */
export async function setPin(client: any, userId: string, input: { pin?: unknown; currentPin?: unknown }, pepper = '') {
  const weak = pinFormatError(input.pin);
  if (weak) fail(weak, weak === 'PIN_TOO_WEAK' ? 'Choose a PIN that is not a repeat or a simple run of numbers.' : 'Your PIN must be exactly six digits.');
  const existing = await client.models.UserPin.get({ id: userId });
  if (existing.errors?.length) throw new Error('Could not read PIN');
  const hash = hashPin(input.pin as string, pepper);
  if (!existing.data) {
    const created = await client.models.UserPin.create({ id: userId, hash, attempts: 0, updatedAt: new Date().toISOString() });
    if (created.errors?.length || !created.data?.id) fail('PIN_CHANGED', 'We could not save your PIN. Try again.');
    return { set: true };
  }
  if (input.currentPin == null || input.currentPin === '') fail('PIN_CURRENT_REQUIRED', 'Enter your current PIN to change it.');
  refuseCheck(await checkPin(client, userId, input.currentPin, pepper));
  const row = (await client.models.UserPin.get({ id: userId })).data;
  if (!row || !await writePin(client, row, { hash, attempts: 0, lockedUntil: null, updatedAt: new Date().toISOString() })) fail('PIN_CHANGED', 'Your PIN changed. Try again.');
  return { set: true };
}

export async function pinStatus(client: any, userId: string) {
  const row = (await client.models.UserPin.get({ id: userId })).data;
  return { hasPin: !!row?.hash, locked: !!row && (row.attempts ?? 0) >= PIN_MAX_ATTEMPTS && !!row.lockedUntil && Date.parse(row.lockedUntil) > Date.now() };
}

export interface ReleaseApprovalOptions {
  pepper?: string;
  /** When true, a user with no PIN must set one before any release. Default keeps the password path for accounts that have not yet. */
  strict?: boolean;
  password?: (sub: string, password: unknown) => Promise<void>;
}

/**
 * Money leaves only after the user's Cleer PIN. Accounts that have not set a PIN yet confirm with their password
 * (no authenticator code is asked for) until PIN_ENFORCED=true makes the PIN mandatory.
 */
export async function requireReleaseApproval(client: any, sub: string, input: { pin?: unknown; password?: unknown }, options: ReleaseApprovalOptions = {}) {
  const row = (await client.models.UserPin.get({ id: sub })).data;
  if (row?.hash) {
    if (typeof input.pin !== 'string' || !input.pin) fail('PIN_REQUIRED', 'Enter your Cleer PIN to continue.');
    refuseCheck(await checkPin(client, sub, input.pin, options.pepper ?? ''));
    return;
  }
  if (options.strict) fail('PIN_NOT_SET', 'Set a Cleer PIN to move money.');
  await (options.password ?? ((s: string, p: unknown) => requireReleaseAuthentication(s, p, undefined)))(sub, input.password);
}

export const pinPepper = (source: NodeJS.ProcessEnv = process.env) => source.PIN_PEPPER ?? '';
export const pinEnforced = (source: NodeJS.ProcessEnv = process.env) => source.PIN_ENFORCED === 'true';
