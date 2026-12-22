import { createHash, randomInt } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { withinRateLimit } from './rate-limit';
import { getMessaging } from './providers/messaging-provider';

/**
 * Unlocking a shared link in the page: a 6-digit code is texted to the number the deal was sent to (never a number
 * the visitor types), and entering it shows the invitee's view. Paying still needs a Cleer account.
 */
const fail = (code: string, msg?: string): never => { const e = new Error(msg ? `${code}|${msg}` : code); e.name = code; throw e; };
/** sendsAllHour / sendsAllDay: codes for all deal links together (penetration test F1, 22 Dec 2026). */
export const LINK_OTP = { ttlSec: 600, maxAttempts: 5, sendsPerHour: 3, sendsPerIpHour: 10, sendsAllHour: 200, sendsAllDay: 1000 } as const;

const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const hash = (agreementId: string, code: string) => createHash('sha256').update(`${agreementId}:${code}`).digest('hex');
const key = (agreementId: string) => ({ id: `LINKOTP#${agreementId}` });

/** Whether this deal's link can be unlocked by a texted code: locked to a number, and still open. */
export function linkOtpEligible(a: any, now = Date.now()) {
  return !!a && !!a.linkLocked && !!a.invitedPhone && !a.linkRevokedAt
    && !(a.linkExpiresAt && Date.parse(a.linkExpiresAt) < now) && ['AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(a.status ?? '');
}

export async function startLinkOtp(client: any, shortCode: unknown, ip: string | null, opts: {
  store?: any; table?: string; limit?: typeof withinRateLimit; send?: (to: string, text: string) => Promise<unknown>; now?: number;
} = {}) {
  const { store = db, table = process.env.AI_BUDGET_TABLE, limit = withinRateLimit, now = Date.now() } = opts;
  const code = String(shortCode ?? '').trim().toUpperCase();
  if (!/^[A-Z0-9]{4}-[A-Z0-9]{4}(-[A-Z0-9]{4})?$/.test(code)) fail('NOT_AVAILABLE', 'This link is no longer available.');
  const { data } = await client.models.Agreement.listAgreementByShortCode({ shortCode: code });
  const a = data?.[0];
  if (!linkOtpEligible(a, now)) fail('NOT_AVAILABLE', 'This link is no longer available.');
  if (!table) fail('UNAVAILABLE', 'Codes are not available right now.');
  if (ip && !(await limit('linkOtpIp', ip, LINK_OTP.sendsPerIpHour, 3600))) fail('TOO_MANY', 'Too many codes. Try again in an hour.');
  if (!(await limit('linkOtp', a.id, LINK_OTP.sendsPerHour, 3600))) fail('TOO_MANY', 'Too many codes for this link. Try again in an hour.');
  if (!(await limit('linkOtpAll', 'hour', LINK_OTP.sendsAllHour, 3600)) || !(await limit('linkOtpAll', 'day', LINK_OTP.sendsAllDay, 86_400))) {
    console.error('LINK_OTP_CAP_REACHED');
    fail('BUSY', 'Codes are paused for a short while. Sign in to Cleer to open the deal, or try again later.');
  }
  const otp = String(randomInt(0, 1_000_000)).padStart(6, '0');
  await store.send(new PutCommand({ TableName: table, Item: { ...key(a.id), codeHash: hash(a.id, otp), attempts: 0, expiresAt: Math.floor(now / 1000) + LINK_OTP.ttlSec } }));
  const send = opts.send ?? ((to: string, text: string) => getMessaging().sendSms(to, text));
  await send(a.invitedPhone, `Your Cleer code is ${otp}. It opens the deal you were sent and expires in 10 minutes. Don’t share it.`);
  const p = String(a.invitedPhone);
  return { sentTo: p.length > 7 ? `${p.slice(0, 7)} ••• ${p.slice(-4)}` : '••••' };
}

/** True when the code matches. Wrong codes count; after 5 the code is spent and a new one must be sent. */
export async function checkLinkOtp(agreementId: string, code: unknown, opts: { store?: any; table?: string; now?: number } = {}) {
  const { store = db, table = process.env.AI_BUDGET_TABLE, now = Date.now() } = opts;
  if (!table || !/^\d{6}$/.test(String(code ?? ''))) return false;
  // The attempt is taken before the code is compared, in one conditional write, so a burst of
  // parallel guesses cannot all slip in under the cap.
  try {
    await store.send(new UpdateCommand({ TableName: table, Key: key(agreementId), UpdateExpression: 'ADD attempts :one',
      ConditionExpression: 'attribute_exists(codeHash) AND attempts < :max', ExpressionAttributeValues: { ':one': 1, ':max': LINK_OTP.maxAttempts } }));
  } catch { return false; }
  const item = (await store.send(new GetCommand({ TableName: table, Key: key(agreementId), ConsistentRead: true })))?.Item;
  if (!item || item.expiresAt * 1000 < now || item.attempts > LINK_OTP.maxAttempts) return false;
  if (item.codeHash !== hash(agreementId, String(code))) return false;
  // A right code gives its attempt back, so the invited person can reopen the link while the code lasts.
  await store.send(new UpdateCommand({ TableName: table, Key: key(agreementId), UpdateExpression: 'ADD attempts :back', ExpressionAttributeValues: { ':back': -1 } })).catch(() => undefined);
  return true;
}
