import { createHash } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DeleteCommand, DynamoDBDocumentClient, GetCommand, PutCommand } from '@aws-sdk/lib-dynamodb';
import { V3_PREFIX, fetchV3Transaction } from './flutterwave-v3';
import { cardCountry, isChargeSuccessful } from './funding-check';
import { RULES } from './rules';

/**
 * Saving a card (shared/saved-cards.ts has the whole feature). Kept apart so the verify paths (webhook, refreshCollection)
 * load only this. The token lives in the SavedCardVault table (SAVED_CARD_TABLE), which only payment functions read.
 */
type Store = { send: (command: any) => Promise<any> };
export const vaultDb = DynamoDBDocumentClient.from(new DynamoDBClient({}));
export const vaultTable = () => process.env.SAVED_CARD_TABLE;
export const cardKey = (id: string) => ({ id: `CARD#${id}` });
const askKey = (reference: string) => ({ id: `SAVEASK#${reference}` });
const ASK_KEEP_SEC = 2 * 86_400;
export const SAVED_CARD_ACTOR = 'SYSTEM:SAVED_CARD';

export type ParsedCard = { token: string; last4: string; brand: string; expiryMonth: number; expiryYear: number; issuerCountry: string | null };
/** What the app is ever given about a saved card. */
export type SavedCardView = { id: string; brand: string; last4: string; expiryMonth: number; expiryYear: number; createdAt: string | null };

/** The card on a verified Flutterwave transaction, or null when it has no usable token. */
export function cardFromVerified(raw: any): ParsedCard | null {
  const card = raw?.card;
  if (!card || typeof card.token !== 'string' || !card.token.trim() || card.token.length > 200) return null;
  const last4 = String(card.last_4digits ?? card.last4 ?? '').trim();
  if (!/^\d{4}$/.test(last4)) return null;
  const expiry = /^(\d{1,2})\s*\/\s*(\d{2}|\d{4})$/.exec(String(card.expiry ?? '').trim());
  if (!expiry) return null;
  const month = Number(expiry[1]), year = expiry[2].length === 2 ? 2000 + Number(expiry[2]) : Number(expiry[2]);
  if (month < 1 || month > 12 || year < 2000 || year > 2100) return null;
  const brand = String(card.type ?? card.brand ?? '').toUpperCase().replace(/[^A-Z ]/g, '').trim().slice(0, 20) || 'CARD';
  const country = cardCountry({ card: { country: card.country } } as any);
  return { token: card.token.trim(), last4, brand, expiryMonth: month, expiryYear: year, issuerCountry: country };
}

/** One row per card per person: the same card saved twice lands on the same id. */
export function savedCardId(ownerId: string, c: Pick<ParsedCard, 'brand' | 'last4' | 'expiryMonth' | 'expiryYear'>) {
  return createHash('sha256').update(`cleer-saved-card:v1:${ownerId}:${c.brand}:${c.last4}:${c.expiryMonth}/${c.expiryYear}`).digest('hex').slice(0, 32);
}

/** A card works to the end of its expiry month. */
export function cardExpired(c: { expiryMonth: number; expiryYear: number }, now = Date.now()) {
  return Date.UTC(c.expiryYear, c.expiryMonth, 1) <= now;
}

/** A card the deal's normal total can be charged on: issued in Nigeria, or the provider did not say. */
export const nigerianCard = (issuerCountry?: string | null) => !issuerCountry || issuerCountry === 'NG';

export const savedCardView = (c: any): SavedCardView => ({ id: c.id, brand: c.brand, last4: c.last4, expiryMonth: c.expiryMonth, expiryYear: c.expiryYear, createdAt: c.createdAt ?? null });

/** The buyer's choice at checkout, kept with the payment reference until the payment is verified. */
export async function rememberSaveChoice(ownerId: string, agreementId: string, reference: string, save: boolean,
  opts: { store?: Store; table?: string; now?: number } = {}) {
  const { store = vaultDb, table = vaultTable(), now = Date.now() } = opts;
  if (!table || !RULES.savedCards.on || !/^[0-9a-f]{32}$/.test(reference)) return false;
  if (!save) { await store.send(new DeleteCommand({ TableName: table, Key: askKey(reference) })).catch(() => undefined); return false; }
  await store.send(new PutCommand({ TableName: table, Item: { ...askKey(reference), ownerId, agreementId, askedAt: now, expiresAt: Math.floor(now / 1000) + ASK_KEEP_SEC } }));
  return true;
}

type SaveDeps = { store?: Store; table?: string; now?: number; fetchTransaction?: (chargeId: string) => Promise<any | null> };

/**
 * Called after a payment has been verified and settled. Keeps the card if the buyer asked, reading everything from
 * Flutterwave's verified transaction. Never throws: a card that can't be saved never touches the payment.
 */
export async function saveCardAfterVerifiedCharge(client: any, txId: string, chargeId: string, deps: SaveDeps = {}): Promise<string> {
  const { store = vaultDb, table = vaultTable(), now = Date.now(), fetchTransaction = fetchV3Transaction } = deps;
  try {
    if (!table || !RULES.savedCards.on || typeof chargeId !== 'string' || !chargeId.startsWith(V3_PREFIX)) return 'OFF';
    const { data: tx, errors } = await client.models.Transaction.get({ id: txId });
    if (errors?.length || !tx?.reference) return 'NO_PAYMENT';
    const { Item: ask } = await store.send(new GetCommand({ TableName: table, Key: askKey(tx.reference), ConsistentRead: true }));
    if (!ask?.ownerId) return 'NOT_ASKED';
    // Only a payment already settled by the verify path, for the person who asked, made with this very charge.
    if (tx.status !== 'SUCCESSFUL' || tx.flutterwaveId !== chargeId || tx.owner !== ask.ownerId || tx.paymentMethodType !== 'CARD') return 'NOT_VERIFIED';
    const raw = await fetchTransaction(chargeId);
    if (!raw || !isChargeSuccessful(raw) || raw.tx_ref !== tx.reference || String(raw.currency ?? '').toUpperCase() !== 'NGN') return 'NOT_VERIFIED';
    const card = cardFromVerified(raw);
    if (!card) return 'NO_TOKEN';
    if (cardExpired(card, now)) return 'EXPIRED';
    const ownerId = ask.ownerId as string, id = savedCardId(ownerId, card);
    const email = typeof raw.customer?.email === 'string' ? raw.customer.email.slice(0, 200) : null;
    await store.send(new PutCommand({ TableName: table, Item: { ...cardKey(id), ownerId, token: card.token, email, savedAt: now } }));
    const at = new Date(now).toISOString();
    const existing = await client.models.SavedCard.get({ id });
    const row = { id, ownerId, brand: card.brand, last4: card.last4, expiryMonth: card.expiryMonth, expiryYear: card.expiryYear, issuerCountry: card.issuerCountry };
    const saved = existing.data ? await client.models.SavedCard.update(row) : await client.models.SavedCard.create({ ...row, createdAt: at });
    if (saved.errors?.length) {
      // A card the app can't list can't be used or deleted: don't leave its token behind.
      if (!existing.data) await store.send(new DeleteCommand({ TableName: table, Key: cardKey(id) })).catch(() => undefined);
      return 'SAVE_FAILED';
    }
    await store.send(new DeleteCommand({ TableName: table, Key: askKey(tx.reference) })).catch(() => undefined);
    return existing.data ? 'UPDATED' : 'SAVED';
  } catch (error) {
    console.warn('SAVED_CARD_NOT_SAVED', String((error as Error)?.name ?? 'Error'));
    return 'FAILED';
  }
}

