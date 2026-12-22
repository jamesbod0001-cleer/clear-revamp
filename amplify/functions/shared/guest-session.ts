import { createHash, createHmac, randomInt, timingSafeEqual } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { withinRateLimit } from './rate-limit';
import { getMessaging } from './providers/messaging-provider';
import { canonicalPhone } from './contact-claims';
import { assertGuestNumberSafe, type SimSwapCheck } from './guest-risk';
import { verifyGuestBvn, type GuestIdDeps } from './guest-identity';

/**
 * Pay without an account (PayBtn-5/6/7), owner's choice 9 Dec 2026: a phone-verified guest. The buyer types their
 * number, gets a 6-digit code by text, and entering it gives a short-lived guest session for that number only. No
 * password and no account; the deals they make are tied to the number, and "Create my account" later claims them.
 *
 * Same limits as the deal-link code (link-otp.ts): 10 minutes, 5 tries, 3 texts an hour per number, 10 per network
 * address. Before a code is sent the number must pass guest-risk.ts (country, reports, restrictions, recent SIM swap),
 * which fails closed. The session is signed with HANDOVER_CODE_KEY (or GUEST_SESSION_KEY when set) and lasts GUEST.sessionSec; it carries the number and nothing
 * else. Off until GUEST_CHECKOUT_ENABLED is 'true' (the checkout steps that use it ship in later pull requests).
 */
const fail = (code: string, msg?: string): never => { const e = new Error(msg ? `${code}|${msg}` : code); e.name = code; throw e; };
/** The key guest sessions are signed with: GUEST_SESSION_KEY when one is set, otherwise HANDOVER_CODE_KEY (the same secret; public-lookup carries it once to stay under Lambda's 4 KB settings limit). */
const guestSessionKey = () => process.env.GUEST_SESSION_KEY || process.env.HANDOVER_CODE_KEY;
/** sendsAllHour / sendsAllDay: codes texted to all numbers together, so nobody can run up Cleer's SMS bill by asking
 * for codes to thousands of numbers (penetration test F1, 22 Dec 2026). */
export const GUEST = { ttlSec: 600, maxAttempts: 5, sendsPerHour: 3, sendsPerIpHour: 10, sendsAllHour: 200, sendsAllDay: 1000, sessionSec: 2 * 3600 } as const;

const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const digest = (v: string) => createHash('sha256').update(v).digest('hex');
const codeHash = (phone: string, code: string) => digest(`guest:${phone}:${code}`);
const key = (phone: string) => ({ id: `GUESTOTP#${digest(phone)}` });
const b64 = (s: string) => Buffer.from(s).toString('base64url');

export const guestCheckoutOn = () => process.env.GUEST_CHECKOUT_ENABLED === 'true';

/** "0803 ••• 4567" for the screen: never the whole number back to the page. */
export function maskedNumber(phone: string) {
  const local = phone.startsWith('+234') ? `0${phone.slice(4)}` : phone;
  return `${local.slice(0, 4)} ••• ${local.slice(-4)}`;
}

type Opts = { store?: any; table?: string; limit?: typeof withinRateLimit; send?: (to: string, text: string) => Promise<unknown>; now?: number; enabled?: boolean;
  /** The data client and SIM-swap check for the risk checks (guest-risk.ts). Without a client no code is sent. */
  client?: any; simSwap?: SimSwapCheck };

export async function startGuestCode(rawPhone: unknown, ip: string | null, opts: Opts = {}) {
  const { store = db, table = process.env.AI_BUDGET_TABLE, limit = withinRateLimit, now = Date.now(), enabled = guestCheckoutOn() } = opts;
  if (!enabled) fail('NOT_AVAILABLE', 'Paying without an account isn’t open yet.');
  const phone = canonicalPhone(rawPhone);
  if (!phone) fail('BAD_NUMBER', 'Enter your phone number with its country code.');
  if (!table) fail('UNAVAILABLE', 'Codes are not available right now.');
  if (ip && !(await limit('guestOtpIp', ip, GUEST.sendsPerIpHour, 3600))) fail('TOO_MANY', 'Too many codes. Try again in an hour.');
  if (!(await limit('guestOtp', digest(phone!), GUEST.sendsPerHour, 3600))) fail('TOO_MANY', 'Too many codes for this number. Try again in an hour.');
  if (!(await limit('guestOtpAll', 'hour', GUEST.sendsAllHour, 3600)) || !(await limit('guestOtpAll', 'day', GUEST.sendsAllDay, 86_400))) {
    console.error('GUEST_OTP_CAP_REACHED');
    fail('BUSY', 'Codes are paused for a short while. Make a free account, or try again later.');
  }
  // Who may pay without an account: allowed country, no reports or restrictions, no recent SIM swap. Fails closed.
  if (!opts.client) fail('UNAVAILABLE', 'Paying without an account isn’t available right now.');
  await assertGuestNumberSafe(opts.client, phone!, { simSwap: opts.simSwap, now });
  const otp = String(randomInt(0, 1_000_000)).padStart(6, '0');
  await store.send(new PutCommand({ TableName: table, Item: { ...key(phone!), codeHash: codeHash(phone!, otp), attempts: 0, expiresAt: Math.floor(now / 1000) + GUEST.ttlSec } }));
  const send = opts.send ?? ((to: string, text: string) => getMessaging().sendSms(to, text));
  await send(phone!, `Your Cleer code is ${otp}. Enter it to pay for your order. It expires in 10 minutes. Don’t share it with anyone, not even the seller.`);
  return { sentTo: maskedNumber(phone!) };
}

/**
 * How far a guest is checked. PHONE: the texted code was right. BVN: their BVN is registered to that same number
 * (guest-identity.ts, CBN Tier 1). Paying needs BVN.
 */
export type GuestTier = 'PHONE' | 'BVN';

/** Signs a guest session for this number. */
export function signGuestSession(phone: string, now = Date.now(), secret = guestSessionKey(), tier: GuestTier = 'PHONE', firstName?: string) {
  if (!secret) fail('UNAVAILABLE', 'Paying without an account isn’t available right now.');
  const body = b64(JSON.stringify({ p: phone, t: tier, ...(firstName ? { n: firstName.slice(0, 40) } : {}), exp: Math.floor(now / 1000) + GUEST.sessionSec }));
  return `${body}.${createHmac('sha256', secret!).update(`guest-session:${body}`).digest('base64url')}`;
}

/** The number a guest session is for, when it is genuine, in date and checked to at least [need]; otherwise null. */
export function guestSessionPhone(token: unknown, now = Date.now(), secret = guestSessionKey(), need: GuestTier = 'BVN'): string | null {
  const s = guestSession(token, now, secret);
  return s && (need === 'PHONE' || s.tier === 'BVN') ? s.phone : null;
}

export function guestSession(token: unknown, now = Date.now(), secret = guestSessionKey()): { phone: string; tier: GuestTier; firstName: string } | null {
  if (!secret || typeof token !== 'string' || token.length > 600) return null;
  const [body, sig] = token.split('.');
  if (!body || !sig) return null;
  const want = createHmac('sha256', secret).update(`guest-session:${body}`).digest();
  const got = Buffer.from(sig, 'base64url');
  if (got.length !== want.length || !timingSafeEqual(got, want)) return null;
  try {
    const { p, t, n, exp } = JSON.parse(Buffer.from(body, 'base64url').toString());
    const tier: GuestTier = t === 'BVN' ? 'BVN' : 'PHONE';
    return typeof p === 'string' && canonicalPhone(p) === p && Number(exp) * 1000 > now ? { phone: p, tier, firstName: typeof n === 'string' ? n : '' } : null;
  } catch { return null; }
}

/** A right code gives a guest session; a wrong one counts, and after 5 the code is spent. */
export async function checkGuestCode(rawPhone: unknown, code: unknown, opts: Opts & { secret?: string } = {}) {
  const { store = db, table = process.env.AI_BUDGET_TABLE, now = Date.now(), enabled = guestCheckoutOn() } = opts;
  if (!enabled) fail('NOT_AVAILABLE', 'Paying without an account isn’t open yet.');
  const phone = canonicalPhone(rawPhone);
  const wrong = () => fail('WRONG_CODE', 'That code isn’t right, or it has expired. Check it or send a new one.');
  if (!phone || !table || !/^\d{6}$/.test(String(code ?? ''))) return wrong();
  // The try is taken before comparing, in one conditional write, so parallel guesses can't slip under the cap.
  try {
    await store.send(new UpdateCommand({ TableName: table, Key: key(phone!), UpdateExpression: 'ADD attempts :one',
      ConditionExpression: 'attribute_exists(codeHash) AND attempts < :max', ExpressionAttributeValues: { ':one': 1, ':max': GUEST.maxAttempts } }));
  } catch { return wrong(); }
  const item = (await store.send(new GetCommand({ TableName: table, Key: key(phone!), ConsistentRead: true })))?.Item;
  if (!item || item.expiresAt * 1000 < now || item.attempts > GUEST.maxAttempts || item.codeHash !== codeHash(phone!, String(code))) return wrong();
  // Used once: a right code can't be replayed for a second session.
  await store.send(new UpdateCommand({ TableName: table, Key: key(phone!), UpdateExpression: 'REMOVE codeHash' })).catch(() => undefined);
  return { session: signGuestSession(phone!, now, opts.secret), number: maskedNumber(phone!), expiresInSec: GUEST.sessionSec };
}

/**
 * After the code: the guest's BVN must be registered to the same number (guest-identity.ts). Gives a session that can
 * pay. Same expiry as a fresh session, so a check can't be used to stretch an old one.
 */
export async function confirmGuestId(token: unknown, bvn: unknown, deps: GuestIdDeps & { client: any; secret?: string; enabled?: boolean }) {
  const { now = Date.now(), enabled = guestCheckoutOn() } = deps;
  if (!enabled) fail('NOT_AVAILABLE', 'Paying without an account isn’t open yet.');
  const s = guestSession(token, now, deps.secret);
  if (!s) fail('SESSION_ENDED', 'Your code has expired. Send a new one.');
  const { firstName } = await verifyGuestBvn(deps.client, s!.phone, bvn, deps);
  return { session: signGuestSession(s!.phone, now, deps.secret, 'BVN', firstName), firstName, number: maskedNumber(s!.phone) };
}
