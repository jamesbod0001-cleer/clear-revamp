/** A superseded checkout no longer controls delivery. Any later collection is reviewed separately. */
export const EXPIRED_CHECKOUT_ACTOR = 'SYSTEM:SUPERSEDED_CHECKOUT';
export const CHECKOUT_EDIT_LOCK_MS = 6 * 60 * 60_000;
export const HOSTED_COLLECTION_ID_PREFIX = 'HOSTED-COL-';

/** Only server-created references whose original amount was persisted may supply the historical total. */
export function checkoutAmount(tx: { id?: string; amount?: number } | null | undefined): number | undefined {
  if (!tx?.id?.startsWith('COL-') && !tx?.id?.startsWith(HOSTED_COLLECTION_ID_PREFIX)) return undefined;
  return Number.isFinite(tx.amount) && tx.amount! > 0 ? tx.amount : undefined;
}
