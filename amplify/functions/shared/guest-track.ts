import { guestTrackKeyOk } from './guest-texts';
import { isGuestId } from './guest-deal';
import { maskedNumber } from './guest-session';

/**
 * The guest's tracking page and "This wasn't me" (PayBtn-7). Both open only with the key from the guest's own texts
 * (guest-texts.ts), checked against the deal and the number on it; a wrong key and a missing deal get the same answer.
 */
const fail = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };
const NOT_FOUND = 'This tracking link isn’t valid. Use the link in your latest text from Cleer.';
type Row = Record<string, any>;

export async function guestDeal(client: any, shortCode: unknown, key: unknown, secret: string): Promise<Row> {
  const code = String(shortCode ?? '').trim().toUpperCase();
  if (!/^[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$/.test(code)) fail('NOT_FOUND', NOT_FOUND);
  const { data } = await client.models.Agreement.listAgreementByShortCode({ shortCode: code });
  const a = data?.[0];
  if (!a || !isGuestId(a.senderId) || !a.invitedPhone || !guestTrackKeyOk(secret, a.id, a.invitedPhone, key)) fail('NOT_FOUND', NOT_FOUND);
  return a;
}

const STEPS = ['PAID', 'SENT', 'DELIVERED', 'DONE'] as const;
/** Where the order is, in the board's four steps. */
export function guestStep(a: Row): (typeof STEPS)[number] | 'WAITING_PAYMENT' | 'CANCELLED' | 'PROBLEM' {
  const s = String(a.status ?? '');
  if (['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(s)) return 'WAITING_PAYMENT';
  if (['CANCELLED', 'REJECTED', 'EXPIRED', 'REFUNDED'].includes(s)) return 'CANCELLED';
  if (s === 'DISPUTED' || a.payoutHold === true) return 'PROBLEM';
  if (['RELEASED', 'PROCESSING_RELEASE'].includes(s)) return 'DONE';
  if (s === 'READY_FOR_RELEASE') return 'DELIVERED';
  if (a.activeShipmentId) return 'SENT';
  return 'PAID';
}

/** What the tracking page shows. Never the address, the seller's bank or the guest's full number. */
export async function guestTrack(client: any, shortCode: unknown, key: unknown, secret: string) {
  const a = await guestDeal(client, shortCode, key, secret);
  const { data: seller } = await client.models.User.get({ id: a.recipientId });
  return {
    shortCode: a.shortCode, description: a.description, amount: a.amount, currency: a.currency,
    deliveryFee: a.deliveryFee ?? 0, collect: a.deliveryChoice === 'SELF', area: a.deliveryDropoffArea ?? null,
    step: guestStep(a), sellerFirstName: String(seller?.firstName ?? '').trim().split(/\s+/)[0] || null,
    sendBy: a.deliverBy ?? null, number: maskedNumber(a.invitedPhone), shipmentId: a.activeShipmentId ?? null,
  };
}

/**
 * "This wasn't me": the number's owner says they didn't make this order. Unpaid: its time to pay ends at once. Paid: the money stays
 * held (no payout), and staff get a high case to refund it to where it came from. The guest record is frozen either
 * way, so the number can't pay as a guest again until staff clear it.
 */
export async function guestNotMe(client: any, shortCode: unknown, key: unknown, secret: string, now = new Date().toISOString()) {
  const a = await guestDeal(client, shortCode, key, secret);
  await client.models.User.update({ id: a.senderId, accountStatus: 'FROZEN' });
  const unpaid = ['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(String(a.status ?? ''));
  if (unpaid) {
    // Its time to pay ends now. The deadlines sweep then cancels it the usual way, which first checks no payment is
    // still on its way, so a payment that lands meanwhile is refunded rather than lost.
    await client.models.Agreement.update({ id: a.id, payBy: new Date(Date.parse(now) - 1000).toISOString(), statusReason: 'GUEST_NOT_ME', lastUpdatedBy: 'GUEST_NOT_ME' } as any);
    return { stopped: true, paid: false };
  }
  if (!['CANCELLED', 'REFUNDED', 'RELEASED'].includes(String(a.status ?? ''))) {
    await client.models.Agreement.update({ id: a.id, payoutHold: true, payoutHoldReason: 'GUEST_NOT_ME', lastUpdatedBy: 'GUEST_NOT_ME' } as any);
  }
  const id = `guest-not-me-${a.id}`;
  const { data: open } = await client.models.ExceptionCase.get({ id });
  if (!open) {
    await client.models.ExceptionCase.create({ id, kind: 'ACCOUNT_TAKEOVER', severity: 'HIGH', status: 'OPEN', agreementId: a.id, userId: a.senderId,
      summary: 'The number on a guest order says it didn’t make it. The payout is held.',
      suggestedAction: 'Call the number. If it wasn’t them, refund to the card or account that paid and look at the seller. Never refund anywhere else.',
      createdAt: now });
  }
  return { stopped: true, paid: true };
}
