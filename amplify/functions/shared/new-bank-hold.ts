import { RULES } from './rules';

/**
 * Every new payout bank account waits 24 hours before its first payout (RULES.payouts.newBankHoldMs), however it was
 * added: in the app, by the ₦50 bank check, or by claiming the account a buyer named. A stolen sign-in that adds its
 * own bank cannot be paid at once, and the owner has a day to notice.
 *
 * The app saves a payout account straight to the database, with no server code in between, so the wait is worked out
 * from when the account was saved and is applied where payouts are sent.
 */

/** Accounts saved before this rule existed are not held. */
export const NEW_BANK_HOLD_FROM_MS = Date.parse('2026-12-07T00:00:00+01:00');

/** When the wait for this payout account ends (ms), or 0 when it has none. Only the account's owner is held by it. */
export function newBankHoldEndsMs(destination: { userId?: string | null; createdAt?: string | null } | null | undefined, ownerId: string | null | undefined): number {
  if (!destination || !ownerId || destination.userId !== ownerId) return 0;
  const saved = Date.parse(destination.createdAt ?? '');
  if (!Number.isFinite(saved) || saved < NEW_BANK_HOLD_FROM_MS) return 0;
  return saved + RULES.payouts.newBankHoldMs;
}

/**
 * Holds this person's payouts until `untilMs` (24 hours from now unless given). An existing later hold is kept: a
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
