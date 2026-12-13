import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand } from '@aws-sdk/lib-dynamodb';
import { RULES } from './rules';

/**
 * Every new payout bank account waits an hour before its first payout (RULES.payouts.newBankHoldMs), however it was
 * added: in the app, by the ₦50 bank check, or by claiming the account a buyer named. A stolen sign-in that adds its
 * own bank cannot be paid at once. An honest seller never notices: a deal takes longer than that to pay, deliver and
 * pass the buyer's time to report a problem.
 *
 * The wait is a day (RULES.payouts.newBankHoldAfterResetMs) when the owner replaced a forgotten password or recovered
 * their number in the last day: that is what a stolen sign-in looks like, and the real owner needs the time to notice.
 *
 * Staff can end one account's wait early (two people, admin action payout.releaseNewBankHold). That is recorded in the
 * account security table, beside password resets and account locks, and forgotten once no wait could still apply.
 *
 * The app saves a payout account straight to the database, with no server code in between, so the wait is worked out
 * from when the account was saved and is applied where payouts are sent.
 */

/** Accounts saved before this rule existed are not held. */
export const NEW_BANK_HOLD_FROM_MS = Date.parse('2026-12-07T00:00:00+01:00');

/** When the wait for this payout account ends (ms), or 0 when it has none. Only the account's owner is held by it. */
export function newBankHoldEndsMs(destination: { userId?: string | null; createdAt?: string | null } | null | undefined, ownerId: string | null | undefined,
  resetAtMs = 0, nowMs = Date.now()): number {
  if (!destination || !ownerId || destination.userId !== ownerId) return 0;
  const saved = Date.parse(destination.createdAt ?? '');
  if (!Number.isFinite(saved) || saved < NEW_BANK_HOLD_FROM_MS) return 0;
  return saved + (recentReset(resetAtMs, nowMs) ? RULES.payouts.newBankHoldAfterResetMs : RULES.payouts.newBankHoldMs);
}

/**
 * When the wait for this account ends (0 when staff ended it), having looked up whether its owner reset their password
 * or recovered their number in the last day. Only an account still inside the longest wait needs those lookups. What
 * cannot be read is taken the careful way: a reset that just happened, and no staff release.
 */
export async function newBankHoldAfterResetCheck(destination: Parameters<typeof newBankHoldEndsMs>[0] & { accountNumber?: string | null; bankCode?: string | null }, ownerId: string | null | undefined,
  readResetAtMs: (sub: string) => Promise<number>, onError: (error: unknown) => void = () => {}, nowMs = Date.now(),
  readReleased: (sub: string, destination: any) => Promise<boolean> = holdReleased): Promise<number> {
  if (!ownerId || newBankHoldEndsMs(destination, ownerId, nowMs, nowMs) <= nowMs) return newBankHoldEndsMs(destination, ownerId, 0, nowMs);
  let resetAt: number;
  try { resetAt = await readResetAtMs(ownerId); } catch (error) { onError(error); resetAt = nowMs; }
  const ends = newBankHoldEndsMs(destination, ownerId, resetAt, nowMs);
  if (ends <= nowMs) return ends;
  try { if (await readReleased(ownerId, destination)) return 0; } catch (error) { onError(error); }
  return ends;
}

type Store = { send: (command: any) => Promise<any> };
/** Where staff releases are kept. Tests put their own store here. */
export const releaseStore: { current: Store } = { current: DynamoDBDocumentClient.from(new DynamoDBClient({})) };
const releaseKey = (sub: string, destination: { accountNumber?: string | null; bankCode?: string | null }) => ({ id: `BANKHOLDOFF#${sub}#${destination.bankCode}#${destination.accountNumber}` });

/** Staff ended this account's wait. Kept for as long as any new-bank wait on it could still apply, then it expires. */
export async function recordHoldRelease(sub: string, destination: { accountNumber?: string | null; bankCode?: string | null; createdAt?: string | null }, by: string,
  nowMs = Date.now(), store: Store = releaseStore.current, table = process.env.ACCOUNT_SECURITY_TABLE): Promise<boolean> {
  if (!table || !sub || !destination.accountNumber || !destination.bankCode) return false;
  const until = Math.max(longestNewBankHoldEndsMs(destination), nowMs) + 3_600_000;
  await store.send(new PutCommand({ TableName: table, Item: { ...releaseKey(sub, destination), releasedAt: nowMs, releasedBy: by, expiresAt: Math.ceil(until / 1000) } }));
  return true;
}

/** True when staff ended the wait on this account. False when there is nowhere to look. */
export async function holdReleased(sub: string, destination: { accountNumber?: string | null; bankCode?: string | null }, store: Store = releaseStore.current, table = process.env.ACCOUNT_SECURITY_TABLE): Promise<boolean> {
  if (!table || !sub || !destination?.accountNumber || !destination?.bankCode) return false;
  const { Item } = await store.send(new GetCommand({ TableName: table, Key: releaseKey(sub, destination), ConsistentRead: true }));
  return Number(Item?.releasedAt) > 0;
}

/** True when a forgotten password was replaced, or the number recovered, within the last day. A time ahead of the clock counts. */
export const recentReset = (resetAtMs: number, nowMs = Date.now()) => resetAtMs > 0 && nowMs - resetAtMs < RULES.payouts.newBankHoldAfterResetMs;

/**
 * What staff see of a new-bank wait on one payout account: when it ends, or null when there is none to release. A hold
 * that ends later than any new-bank wait could is something else (an account lock) and is never offered for release.
 */
export function newBankWaitFor(user: { id?: string | null; firstPayoutHoldUntil?: string | null } | null | undefined, destination: any, nowMs = Date.now(), released = false): { until: string } | { locked: true } | null {
  if (!user?.id || !destination || destination.userId !== user.id || released) return null;
  const stored = Date.parse(user.firstPayoutHoldUntil ?? '') || 0;
  if (stored > nowMs && stored > longestNewBankHoldEndsMs(destination)) return { locked: true };
  const until = Math.max(stored, newBankHoldEndsMs(destination, user.id, 0, nowMs));
  return until > nowMs ? { until: new Date(until).toISOString() } : null;
}

/** The longest a new-bank wait can end after the account was saved. A hold later than this is some other hold (an account lock). */
export const longestNewBankHoldEndsMs = (destination: { createdAt?: string | null } | null | undefined) =>
  (Date.parse(destination?.createdAt ?? '') || 0) + RULES.payouts.newBankHoldAfterResetMs;

/**
 * Holds this person's payouts until `untilMs` (the new-bank wait from now unless given). An existing later hold is kept: a
 * hold is never shortened. Returns when the hold now ends (ms).
 */
export async function holdForNewBank(client: any, userId: string, untilMs = Date.now() + RULES.payouts.newBankHoldMs, known?: { firstPayoutHoldUntil?: string | null } | null): Promise<number> {
  const user = known ?? (await client.models.User.get({ id: userId })).data;
  const existing = Date.parse(user?.firstPayoutHoldUntil ?? '');
  if (Number.isFinite(existing) && existing >= untilMs) return existing;
  const saved = await client.models.User.update({ id: userId, firstPayoutHoldUntil: new Date(untilMs).toISOString() } as any);
  if (saved.errors?.length) throw new Error('New bank hold could not be saved');
  return untilMs;
}
