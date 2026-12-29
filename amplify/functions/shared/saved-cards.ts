import { randomBytes } from 'node:crypto';
import { DeleteCommand, GetCommand, PutCommand } from '@aws-sdk/lib-dynamodb';
import { SAVED_CARD_ACTOR, cardExpired, cardKey, nigerianCard, savedCardView, vaultDb as db, vaultTable, type SavedCardView } from './saved-card-vault';
export * from './saved-card-vault';
import { fail } from './auth.utils';
import { HOSTED_COLLECTION_ID_PREFIX } from './checkout-attempt-policy';
import { HOSTED_PREFIX, chargeV3Token, fetchV3Charge, type TokenizedChargeAnswer } from './flutterwave-v3';
import { isChargeSuccessful } from './funding-check';
import { hostedLockKey, savedCardLockSpent } from './hosted-checkout-lock';
import { settleMoneyFailure } from './payment-settlement';
import { RULES } from './rules';
import { readLock, deviceStanding } from './takeover-lock';
import { passwordResetAtMs } from './password-reset-guard';
import { devicesOf, usernameOf, type Device } from './device-labels';
import { withinRateLimit } from './rate-limit';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';

type Store = { send: (command: any) => Promise<any> };

/**
 * Saved cards (owner, 28 Dec 2026). A buyer ticks "Save this card for next time" on a card payment; once Flutterwave
 * has VERIFIED that payment (the webhook or the verify check, never the app), the card's token is kept and the buyer
 * can pay with it next time.
 *
 *  - Cleer never sees the card number. Flutterwave's token is kept in the SavedCardVault table (SAVED_CARD_TABLE),
 *    which only the payment functions can read. The app's SavedCard row has the brand, last four digits and expiry.
 *  - The brand, last four, expiry and issuing country come from Flutterwave's verified transaction, never the app.
 *  - Paying with one charges the token with a payment reference like any other card payment's (32 hex characters,
 *    a HOSTED-COL- record with a hosted_ id). The charge's answer marks nothing paid: the same verify path as the
 *    hosted page (refreshCollection, and the webhook) settles it.
 *  - Above RULES.savedCards.maxChargeNaira, while the account is under a security hold, or for a card not issued in
 *    Nigeria, the buyer pays with a new card on Flutterwave's page.
 *  - A saved-card attempt takes the same per-deal lock as the hosted page, so two card payments can't run at once.
 */

export type HoldDeps = { now?: number; locked?: () => Promise<boolean>; resetAt?: () => Promise<number>; devices?: () => Promise<Device[]> };
export type HoldReason = 'LOCKED' | 'PASSWORD_RESET' | 'NEW_DEVICE' | 'CHECK_FAILED';

/**
 * The security holds that stop a saved card (RULES.security): the account is locked after a suspected takeover, the
 * password was replaced in the last passwordResetReleaseWaitMs, or the caller is on a phone new to an account that has
 * an older one. A check that can't be made counts as a hold: the buyer can still pay with a new card.
 */
export async function savedCardHold(sub: string, deviceKey: string | null, deps: HoldDeps = {}): Promise<HoldReason | null> {
  const now = deps.now ?? Date.now();
  try {
    if (await (deps.locked ?? (async () => !!(await readLock(sub))))()) return 'LOCKED';
    const resetAt = await (deps.resetAt ?? (() => passwordResetAtMs(sub)))();
    if (resetAt > 0 && now - resetAt < RULES.security.passwordResetReleaseWaitMs) return 'PASSWORD_RESET';
    const devices = await (deps.devices ?? (() => accountDevices(sub)))();
    if (deviceStanding(devices, deviceKey, now).newcomer) return 'NEW_DEVICE';
    return null;
  } catch (error) {
    console.warn('SAVED_CARD_HOLD_CHECK_FAILED', String((error as Error)?.name ?? 'Error'));
    return 'CHECK_FAILED';
  }
}

async function accountDevices(sub: string): Promise<Device[]> {
  const source = process.env;
  if (!source.USER_POOL_ID) throw new Error('USER_POOL_ID missing');
  const cognito = new CognitoIdentityProviderClient({});
  const username = await usernameOf(sub, cognito, source);
  if (!username) throw new Error('User not found');
  return devicesOf(username, cognito, source);
}

/** The caller's saved cards, newest first. Expired ones are left out. */
export async function listSavedCards(client: any, sub: string, now = Date.now()): Promise<SavedCardView[]> {
  const out: any[] = [];
  let nextToken: string | null | undefined;
  do {
    const page = await client.models.SavedCard.savedCardsByOwner({ ownerId: sub }, { nextToken, limit: 50 });
    if (page.errors?.length) throw new Error('Saved cards could not be read');
    out.push(...(page.data ?? []));
    nextToken = page.nextToken;
  } while (nextToken && out.length < 200);
  return out.filter(c => c.ownerId === sub && !cardExpired(c, now))
    .sort((a, b) => String(b.createdAt ?? '').localeCompare(String(a.createdAt ?? ''))).map(savedCardView);
}

/** What checkout and the Saved cards screen are given: the cards, and whether they may be used now. */
export async function savedCardsOffer(client: any, sub: string, deviceKey: string | null, deps: HoldDeps = {}) {
  if (!RULES.savedCards.on) return { enabled: false, usable: false, maxChargeNaira: RULES.savedCards.maxChargeNaira, cards: [] as SavedCardView[] };
  const cards = await listSavedCards(client, sub, deps.now);
  const hold = cards.length ? await savedCardHold(sub, deviceKey, deps) : null;
  return { enabled: true, usable: !hold, maxChargeNaira: RULES.savedCards.maxChargeNaira, cards };
}

/** Deletes a saved card and its token. Only its owner can. */
export async function deleteSavedCard(client: any, sub: string, id: unknown, opts: { store?: Store; table?: string } = {}) {
  const { store = db, table = vaultTable() } = opts;
  if (typeof id !== 'string' || !/^[0-9a-f]{32}$/.test(id)) fail('NOT_FOUND', 'This card is not saved.');
  const { data: card } = await client.models.SavedCard.get({ id });
  if (!card || card.ownerId !== sub) fail('NOT_FOUND', 'This card is not saved.');
  if (!table) fail('TRY_AGAIN', 'We couldn’t remove this card just now. Try again.');
  // The token goes first: a card row left without one can't be charged, a token left without a row can't be found.
  await store.send(new DeleteCommand({ TableName: table, Key: cardKey(id) }));
  const removed = await client.models.SavedCard.delete({ id });
  if (removed.errors?.length) fail('TRY_AGAIN', 'We couldn’t remove this card just now. Try again.');
  return { removed: true, id };
}

export type ChargeDeps = HoldDeps & {
  store?: Store; table?: string; lockStore?: Store; lockTable?: string;
  rateLimit?: (sub: string) => Promise<boolean>;
  charge?: (r: Parameters<typeof chargeV3Token>[0]) => Promise<TokenizedChargeAnswer>;
  verify?: (hostedId: string) => Promise<any | null>;
  /** The existing verify path (refreshCollection): the only thing that marks the payment paid. */
  settle?: (txId: string) => Promise<void>;
  newReference?: () => string;
};

export type SavedCardPayment = { agreement: any; amount: number; gatewayFee: number; cardId: unknown };
export type SavedCardResult =
  | { status: 'PAID' | 'CHECKING'; id: string; reference: string; amount: number }
  | { status: 'DECLINED' | 'NEEDS_AUTH'; message: string };

export const SAVED_CARD_RATE = { perHour: 5 };

/**
 * Pays a deal with one of the buyer's saved cards. The caller has already checked the deal is the buyer's to pay and
 * worked out the total (client-write payWithSavedCard). Returns PAID once verified, CHECKING while Flutterwave has not
 * said, DECLINED or NEEDS_AUTH when the buyer should use a new card instead.
 */
export async function payWithSavedCard(client: any, sub: string, deviceKey: string | null, p: SavedCardPayment, deps: ChargeDeps = {}): Promise<SavedCardResult> {
  const { store = db, table = vaultTable(), lockStore = db, lockTable = process.env.HOSTED_CHECKOUT_TABLE, now = Date.now() } = deps;
  const useNew = (code: string, message: string) => fail(code, message);
  if (!RULES.savedCards.on || !table || !lockTable) useNew('SAVED_CARD_UNAVAILABLE', 'Saved cards aren’t available right now. Use a new card.');
  if (!(p.amount > 0) || p.agreement?.currency !== 'NGN') useNew('SAVED_CARD_UNAVAILABLE', 'Use a new card for this payment.');
  if (p.amount > RULES.savedCards.maxChargeNaira) useNew('SAVED_CARD_OVER_LIMIT', `For more than ₦${RULES.savedCards.maxChargeNaira.toLocaleString('en-NG')}, pay with a new card.`);
  if (await savedCardHold(sub, deviceKey, deps)) useNew('SAVED_CARD_HELD', 'For your safety, pay with a new card this time.');
  if (!(await (deps.rateLimit ?? ((s: string) => withinRateLimit('saved-card-charge', s, SAVED_CARD_RATE.perHour, 3600)))(sub))) {
    useNew('RATE_LIMITED', 'Too many tries with a saved card. Use a new card, or try again in an hour.');
  }
  const cardId = typeof p.cardId === 'string' && /^[0-9a-f]{32}$/.test(p.cardId) ? p.cardId : '';
  const { data: card } = cardId ? await client.models.SavedCard.get({ id: cardId }) : { data: null };
  if (!card || card.ownerId !== sub) useNew('NOT_FOUND', 'This card is not saved. Use a new card.');
  if (cardExpired(card, now)) useNew('SAVED_CARD_EXPIRED', 'This card has expired. Use a new card.');
  if (!nigerianCard(card.issuerCountry)) useNew('SAVED_CARD_FOREIGN', 'Use a new card for this payment.');
  const { Item: secret } = await store.send(new GetCommand({ TableName: table, Key: cardKey(cardId), ConsistentRead: true }));
  if (!secret?.token || secret.ownerId !== sub) useNew('NOT_FOUND', 'This card is not saved. Use a new card.');

  // The deal's one card-attempt lock, shared with the hosted page: no second card payment while one is open.
  const agreementId = p.agreement.id as string, key = hostedLockKey(agreementId);
  const reference = (deps.newReference ?? (() => randomBytes(16).toString('hex')))();
  const claim = { ...key, owner: sub, amount: p.amount, currency: p.agreement.currency, createdAt: now, state: 'SAVED_CARD', reference };
  const open = () => useNew('PAYMENT_CONFIRMATION_PENDING', 'A card payment for this deal is already open. Check your deal before you pay again.');
  try {
    await lockStore.send(new PutCommand({ TableName: lockTable, Item: claim, ConditionExpression: 'attribute_not_exists(id)' }));
  } catch {
    const { Item: old } = await lockStore.send(new GetCommand({ TableName: lockTable, Key: key, ConsistentRead: true }));
    if (!old || !(await savedCardLockSpent(client, old))) open();
    try {
      await lockStore.send(new PutCommand({ TableName: lockTable, Item: claim, ConditionExpression: '#state = :saved AND #ref = :ref',
        ExpressionAttributeNames: { '#state': 'state', '#ref': 'reference' }, ExpressionAttributeValues: { ':saved': 'SAVED_CARD', ':ref': old.reference } }));
    } catch { open(); }
  }
  const release = () => lockStore.send(new DeleteCommand({ TableName: lockTable, Key: key, ConditionExpression: '#ref = :ref',
    ExpressionAttributeNames: { '#ref': 'reference' }, ExpressionAttributeValues: { ':ref': reference } })).catch(() => undefined);

  // No card payment alongside one already waiting or paid (the same rule as the hosted page).
  const history = await client.models.Transaction.transactionsByAgreement({ agreementId }, { limit: 100 });
  if (history.errors?.length || history.nextToken || !Array.isArray(history.data) ||
      history.data.some((t: any) => t.agreementId === agreementId && ['PENDING', 'SUCCESSFUL'].includes(t.status))) {
    await release();
    open();
  }
  const txId = HOSTED_COLLECTION_ID_PREFIX + reference, hostedId = HOSTED_PREFIX + reference;
  const made = await client.models.Transaction.create({ id: txId, agreementId, reference, flutterwaveId: hostedId, amount: p.amount, currency: p.agreement.currency,
    cleerFee: 0, gatewayFee: p.gatewayFee, paymentMethodType: 'CARD', status: 'PENDING', owner: sub, lastUpdatedBy: sub });
  if (made.errors?.length || !made.data) { await release(); useNew('TRY_AGAIN', 'We couldn’t start this payment. Try again.'); }

  let answer: TokenizedChargeAnswer | null = null;
  try {
    answer = await (deps.charge ?? chargeV3Token)({ token: secret.token, amount: p.amount, currency: 'NGN', email: secret.email, reference, agreementId });
  } catch (error) {
    console.warn('SAVED_CARD_CHARGE_UNANSWERED', String((error as Error)?.name ?? 'Error'));
  }
  // What Flutterwave holds for this reference decides, never the charge's own answer.
  let verified: any | null | undefined;
  try { verified = await (deps.verify ?? fetchV3Charge)(hostedId); } catch { verified = undefined; }
  const paid = { id: hostedId, reference, amount: p.amount };
  if (verified && isChargeSuccessful(verified)) {
    try { await deps.settle?.(txId); } catch (error) { console.warn('SAVED_CARD_SETTLE_DEFERRED', String((error as Error)?.name ?? 'Error')); }
    return { status: 'PAID', ...paid };
  }
  const providerStatus = String(verified?.status ?? '').toLowerCase();
  const refused = !!answer && (answer.httpStatus >= 400 || answer.status === 'error' || answer.chargeStatus === 'failed');
  // Declined: Flutterwave says it failed, or refused it and holds no payment for the reference. Nothing was taken.
  const declined = (!!verified && (providerStatus === 'failed' || providerStatus === 'voided')) || (verified === null && refused);
  // Asked for an OTP or a bank page: nobody holds that page, so this attempt can never complete.
  const needsAuth = !declined && !!answer?.needsAuth && verified !== undefined;
  if (declined || needsAuth) {
    await settleMoneyFailure(client, 'Transaction', txId, needsAuth ? 'CANCELLED' : 'FAILED', needsAuth ? 'Saved card needed authorisation' : 'Saved card declined', SAVED_CARD_ACTOR);
    await release();
    return needsAuth
      ? { status: 'NEEDS_AUTH', message: 'Your bank wants to confirm this payment. Use a new card instead. Nothing was taken.' }
      : { status: 'DECLINED', message: 'This card didn’t go through. Use a new card. Nothing was taken.' };
  }
  // Not answered yet: the payment stays open for the webhook and the regular check. The buyer is told not to pay again.
  return { status: 'CHECKING', ...paid };
}
