import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand } from '@aws-sdk/lib-dynamodb';
import { RULES } from './rules';

/**
 * What happens to money after a forgotten password is replaced.
 *
 * The scam this stops: a buyer has paid and the money is held. The seller talks the buyer into reading out the code
 * Cleer texted ("it confirms your delivery"), uses it to set a new password, signs in as the buyer and releases the
 * money to themselves. A reset needs nothing but that code, and a release needs nothing but the new password.
 *
 * So for RULES.security.passwordResetReleaseWaitMs after a reset, money the buyer releases is sent when that time is
 * up instead of after the usual cool-off. The real buyer still holds the phone, so they can reset again, sign in and
 * report it before anything leaves. An honest buyer who forgot their password can still release at once; the only
 * cost is that the seller is paid later that day.
 *
 * Deliberately not paused: payouts to a seller. They go only to a bank account in the seller's own verified name, and
 * a newly added account waits a full day after a reset like this one (new-bank-hold.ts), so a stolen sign-in gains
 * nothing there.
 *
 * The time of the reset is written by the sign-in service (cognito-post-confirmation) into the table beside it, and
 * expires from there on its own once the rule no longer needs it.
 */
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const key = (sub: string) => ({ id: `PWRESET#${sub}` });
type Store = { send: (command: any) => Promise<any> };

/** Called when Cognito confirms a forgotten-password reset. False when there is nowhere to write it. */
export async function recordPasswordReset(sub: string, nowMs = Date.now(), store: Store = db, table = process.env.ACCOUNT_SECURITY_TABLE): Promise<boolean> {
  if (!table || !sub) return false;
  const until = nowMs + RULES.security.passwordResetReleaseWaitMs;
  // Kept an hour past the wait so a release made in its last minute still finds it.
  await store.send(new PutCommand({ TableName: table, Item: { ...key(sub), resetAt: nowMs, expiresAt: Math.ceil(until / 1000) + 3600 } }));
  return true;
}

/** When this person last replaced a forgotten password (ms), or 0 when they have not done so recently. */
export async function passwordResetAtMs(sub: string, store: Store = db, table = process.env.ACCOUNT_SECURITY_TABLE): Promise<number> {
  if (!table || !sub) return 0;
  const { Item } = await store.send(new GetCommand({ TableName: table, Key: key(sub), ConsistentRead: true }));
  const at = Number(Item?.resetAt);
  return Number.isFinite(at) && at > 0 ? at : 0;
}

/**
 * How long a buyer's own release waits before the money is sent: the usual cool-off, or until the wait after a
 * password reset is over, whichever is later. A reset time in the future (a clock that is ahead) counts as now.
 */
export function releaseCoolOffMs(nowMs: number, resetAtMs: number, rules: { release: { coolOffMs: number }; security: { passwordResetReleaseWaitMs: number } } = RULES): number {
  const usual = rules.release.coolOffMs;
  if (!(resetAtMs > 0)) return usual;
  const waitEnds = Math.min(resetAtMs, nowMs) + rules.security.passwordResetReleaseWaitMs;
  return Math.max(usual, waitEnds - nowMs);
}
