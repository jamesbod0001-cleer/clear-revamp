import { HOSTED_COLLECTION_ID_PREFIX } from './checkout-attempt-policy';
import { HOSTED_PREFIX } from './flutterwave-v3';
import { guestDeal, guestTrack } from './guest-track';
import { hostedCardsEnabled } from './payment-capabilities';

/**
 * A guest back from Flutterwave's card page waits on their order page (/o/<code>?k=<key>). Flutterwave's webhook marks
 * the payment; if it is lost, the page asks here, straight away and then every 15 seconds, as the app does for a
 * signed-in buyer (clientWrite updateTransaction).
 *
 * Safe for anyone to call:
 *  - It opens only with the tracking key the guest was sent back with (and texted), checked as the tracking page checks
 *    it; a wrong key and a missing deal get the same answer, and nothing is asked of Flutterwave.
 *  - It asks Flutterwave about the guest's own card attempts on that deal only: the newest two still pending from the
 *    last 6 hours. Nothing the caller sends is taken as proof of payment; only Flutterwave's answer settles it, through
 *    the same path as the webhook (refreshCollection), so a payment is never counted twice.
 *  - A deal no longer waiting for payment asks nothing. Each deal's checks are limited (`allow`), and the caller's
 *    address is limited by the handler.
 *  - It answers with the tracking page's view, nothing about the payment itself.
 */
const MAX_ATTEMPTS = 2;
const RECENT_MS = 6 * 3_600_000;

type Row = Record<string, any>;
type Deps = { refresh: (txId: string) => Promise<unknown>; allow: (agreementId: string) => Promise<boolean>; now?: number };

/** The guest's own hosted card attempts on the deal that could still be paid, newest first. */
export async function guestCardAttempts(client: any, a: Row, now = Date.now()): Promise<Row[]> {
  const r = await client.models.Transaction.transactionsByAgreement({ agreementId: a.id }, { limit: 50 });
  if (r.errors?.length) throw new Error('Guest payment lookup failed');
  const since = now - RECENT_MS;
  return (r.data ?? [])
    .filter((t: Row) => t.agreementId === a.id && t.owner === a.senderId && t.status === 'PENDING'
      && String(t.id).startsWith(HOSTED_COLLECTION_ID_PREFIX) && String(t.flutterwaveId ?? '').startsWith(HOSTED_PREFIX)
      && Date.parse(String(t.createdAt ?? '')) >= since)
    .sort((x: Row, y: Row) => String(y.createdAt).localeCompare(String(x.createdAt)))
    .slice(0, MAX_ATTEMPTS);
}

export async function guestCheckPayment(client: any, shortCode: unknown, key: unknown, secret: string, deps: Deps) {
  const a = await guestDeal(client, shortCode, key, secret);
  if (a.status === 'AWAITING_FUNDING' && hostedCardsEnabled() && await deps.allow(a.id)) {
    for (const t of await guestCardAttempts(client, a, deps.now)) {
      try { await deps.refresh(t.id); }
      catch (e) { console.warn(JSON.stringify({ level: 'WARN', message: 'GUEST_PAYMENT_CHECK_FAILED', agreementId: a.id, error: String((e as Error)?.message ?? e).slice(0, 200) })); }
    }
  }
  return guestTrack(client, shortCode, key, secret);
}
