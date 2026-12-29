/**
 * Pay on delivery by QR (owner, 28 Dec 2026).
 *
 * The buyer of an unpaid deal that comes to the door (the seller's own rider, the seller, or a meetup) chooses to pay
 * when it arrives. At the door the seller (or their rider) shows a QR of the deal's normal pay link
 * (/agreements/details/<id>?action=pay, the same link Cleer sends on WhatsApp). The buyer scans it and pays through the
 * usual checkout, so the money goes into Cleer's hold exactly as on any deal. The item is handed over only once the
 * bank has confirmed the money: "paid" here is read from the deal's verified funding (paidVerified), never from
 * anything the buyer shows.
 *
 * Nothing here moves money and no new payment path exists. After payment the normal flow carries on unchanged
 * (handover code, inspection window, release).
 *
 * The choice is kept in its own small model (DoorPay, keyed by the deal id), never on Agreement.
 *
 * Riders don't have the app, so the seller can send them a public page (/door/<shortCode>/<token>) that shows the same
 * QR, the amount, the item and the live paid / not paid state. The token is random (24 bytes), only its SHA-256 is
 * stored, and it opens only that deal. It stops working once the deal is paid (the page then says only "Paid"),
 * cancelled, when the buyer turns pay at the door off, when a newer link is made, or 48 hours after it was made.
 * The page never shows the buyer's name, number or address.
 */
import { createHash, randomBytes, timingSafeEqual } from 'node:crypto';
import { fail } from './auth.utils';
import { collectTotal } from './level-perks';
import { listAll } from './list-all';
import { deliveryPaymentBlock } from './payment-eligibility';

/** How long a rider link works after it was made. */
export const DOOR_RIDER_LINK_MS = 48 * 3_600_000;
/** States a deal is in once its payment was confirmed by the bank (set only by the payment webhook's settlement). */
const PAID_STATES = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED', 'DISPUTED'];

export const doorPayUrl = (base: string, agreementId: string) => `${base}/agreements/details/${encodeURIComponent(agreementId)}?action=pay`;
export const doorRiderPath = (shortCode: string, token: string) => `/door/${encodeURIComponent(shortCode)}/${token}`;
const hashToken = (token: string) => createHash('sha256').update(token).digest('hex');

/** What the buyer pays in at checkout: the price plus their share of Cleer's fee (level-perks collectTotal). */
export const doorAmount = (a: any): number => collectTotal({ amount: Number(a?.amount ?? 0), feeBearer: a?.feeBearer, feeWaived: a?.feeWaived });

/** A courier price from a courier company (not the shop's own rider, not a carrier the seller arranged). */
function courierCompanyQuote(raw: unknown): boolean {
  let provider: unknown;
  try { provider = (typeof raw === 'string' ? JSON.parse(raw) : raw as any)?.provider; } catch { provider = null; }
  return typeof provider !== 'string' || (provider !== 'own_rider' && !provider.startsWith('manual:'));
}

/**
 * Whether this deal can be paid at the door: unpaid, one payment in naira, goods that come to the buyer in Nigeria
 * from the seller's own hands (their rider, themselves, or a meetup). A booked courier company can't wait at the door
 * for a payment, so a courier deal is not offered. Returns the reason it isn't, or null.
 */
export function doorPayRefusal(a: any): string | null {
  if (!a) return 'NOT_FOUND';
  if (a.status !== 'AWAITING_FUNDING') return 'NOT_UNPAID';
  if (a.currency !== 'NGN' || a.disbursementType !== 'ONE_TIME') return 'NOT_OFFERED';
  if (String(a.category ?? '').toLowerCase() !== 'physical_goods' || a.serviceKind || a.goodsDestination === 'shippedAbroad') return 'NOT_OFFERED';
  if (a.deliveryChoice === 'COURIER' || (a.deliveryFeeState === 'QUOTED' && courierCompanyQuote(a.deliveryQuote))) return 'COURIER';
  if (!a.recipientId || !a.senderId) return 'NOT_OFFERED';
  if (deliveryPaymentBlock(a)) return 'DELIVERY_NOT_SET';
  return null;
}

/**
 * Paid, as the bank confirmed it: the deal was moved to a funded state by the payment settlement (which runs only after
 * the charge was verified with Flutterwave) and a successful charge is on record for it. A deal's status, fundedAt and
 * a transaction's SUCCESSFUL status are written only by the server, never by the app.
 */
export async function paidVerified(client: any, a: any): Promise<boolean> {
  if (!a?.id || !a.fundedAt || !PAID_STATES.includes(a.status)) return false;
  const rows: any[] = await listAll((nextToken) => client.models.Transaction.list({ filter: { agreementId: { eq: a.id }, status: { eq: 'SUCCESSFUL' } }, nextToken }));
  return rows.some((t) => t.agreementId === a.id && t.status === 'SUCCESSFUL' && (t.type ?? 'CHARGE') === 'CHARGE');
}

async function doorRow(client: any, agreementId: string) {
  const { data } = await client.models.DoorPay.get({ id: agreementId });
  return data ?? null;
}

export type DoorPayState = 'WAITING' | 'PAID' | 'CLOSED';

/** What the buyer and the seller see on the deal page and the seller's door screen. */
export async function doorPayStatus(client: any, a: any, sub: string, now = Date.now()) {
  if (!a || (a.senderId !== sub && a.recipientId !== sub)) fail('NOT_FOUND');
  const row = await doorRow(client, a.id);
  const chosen = row?.status === 'ON';
  const paid = await paidVerified(client, a);
  const state: DoorPayState = paid ? 'PAID' : a.status === 'AWAITING_FUNDING' ? 'WAITING' : 'CLOSED';
  const linkLive = chosen && !paid && !!row?.riderTokenHash && Date.parse(row.riderLinkExpiresAt ?? '') > now;
  return {
    offered: doorPayRefusal(a) == null, chosen, state, paid,
    amount: doorAmount(a), currency: a.currency ?? 'NGN', item: String(a.description ?? '').slice(0, 80),
    riderLinkExpiresAt: linkLive ? row!.riderLinkExpiresAt : null,
  };
}

/** The buyer turns pay at the door on (or off with on: false). The seller is told either way. */
export async function chooseDoorPay(client: any, a: any, sub: string, on: boolean, tell: (userId: string, heading: string, text: string) => Promise<unknown>, now = new Date()) {
  if (!a || a.senderId !== sub) fail('FORBIDDEN', 'Only the buyer can choose how to pay.');
  const row = await doorRow(client, a.id);
  if (on) {
    const refused = doorPayRefusal(a);
    if (refused === 'NOT_UNPAID') fail('NOT_UNPAID', 'This deal is already paid or closed.');
    if (refused === 'COURIER') fail('COURIER', 'A courier company is delivering this one, so it can’t be paid at the door. Pay now instead.');
    if (refused === 'DELIVERY_NOT_SET') fail('DELIVERY_NOT_SET', 'Delivery isn’t settled yet. Once it is, you can choose to pay at the door.');
    if (refused) fail('NOT_OFFERED', 'Paying at the door isn’t available for this deal.');
    if (row?.status === 'ON') return { chosen: true, repeated: true };
    const fields = { id: a.id, status: 'ON', buyerId: a.senderId, sellerId: a.recipientId, chosenAt: now.toISOString(), riderTokenHash: null, riderLinkExpiresAt: null };
    const saved = row ? await client.models.DoorPay.update(fields) : await client.models.DoorPay.create(fields);
    if (saved?.errors?.length) fail('TRY_AGAIN', 'We couldn’t save that. Try again.');
    await tell(a.recipientId, 'The buyer will pay at the door',
      'They’ll scan your Cleer code when it arrives and pay into Cleer’s hold. Hand it over only when your door screen says paid.').catch(() => undefined);
    return { chosen: true };
  }
  if (!row || row.status !== 'ON') return { chosen: false, repeated: true };
  // Off: any rider link stops working at once (the page then says it's closed). Turning it on again starts with no link.
  const saved = await client.models.DoorPay.update({ id: a.id, status: 'OFF' });
  if (saved?.errors?.length) fail('TRY_AGAIN', 'We couldn’t save that. Try again.');
  if (a.status === 'AWAITING_FUNDING') await tell(a.recipientId, 'The buyer will pay before delivery',
    'They turned off paying at the door. Wait for Cleer to confirm their payment before you send it.').catch(() => undefined);
  return { chosen: false };
}

/**
 * The seller makes the rider's link. Each new link replaces the last one, so an old link sent to the wrong person can be
 * stopped by making another. Returns the token once; only its hash is kept.
 */
export async function issueDoorRiderLink(client: any, a: any, sub: string, now = Date.now()) {
  if (!a || a.recipientId !== sub) fail('FORBIDDEN', 'Only the seller can send the pay code to a rider.');
  const row = await doorRow(client, a.id);
  if (row?.status !== 'ON') fail('NOT_CHOSEN', 'The buyer hasn’t chosen to pay at the door.');
  if (await paidVerified(client, a)) fail('ALREADY_PAID', 'The buyer has already paid. Hand it over.');
  if (a.status !== 'AWAITING_FUNDING') fail('NOT_UNPAID', 'This deal is closed.');
  const token = randomBytes(24).toString('base64url');
  const riderLinkExpiresAt = new Date(now + DOOR_RIDER_LINK_MS).toISOString();
  const saved = await client.models.DoorPay.update({ id: a.id, riderTokenHash: hashToken(token), riderLinkExpiresAt, riderLinkAt: new Date(now).toISOString() });
  if (saved?.errors?.length) fail('TRY_AGAIN', 'We couldn’t make the link. Try again.');
  return { token, path: doorRiderPath(a.shortCode, token), expiresAt: riderLinkExpiresAt };
}

export type DoorRiderView =
  | { state: 'NOT_FOUND' | 'EXPIRED' | 'CLOSED' | 'PAID' }
  | { state: 'WAITING'; amount: number; currency: string; item: string; payUrl: string; expiresAt: string };

/**
 * The rider's public page. Only these fields ever leave: the state, and while waiting the amount, the item's name, the
 * pay link and when the link ends. A wrong, unknown or replaced token answers NOT_FOUND, the same as a deal that does
 * not exist, so links can't be probed.
 */
export async function doorRiderView(client: any, shortCode: unknown, token: unknown, base: string, now = Date.now()): Promise<DoorRiderView> {
  const code = typeof shortCode === 'string' ? shortCode.trim().toUpperCase() : '';
  const t = typeof token === 'string' ? token : '';
  if (!/^[A-Z0-9-]{4,24}$/.test(code) || !/^[A-Za-z0-9_-]{32}$/.test(t)) return { state: 'NOT_FOUND' };
  const { data: found, errors } = await client.models.Agreement.listAgreementByShortCode({ shortCode: code });
  if (errors?.length) fail('LOOKUP_UNAVAILABLE', 'We couldn’t check this just now. Try again.');
  const a = (found ?? []).find((x: any) => x?.shortCode === code);
  if (!a) return { state: 'NOT_FOUND' };
  const row = await doorRow(client, a.id);
  const want = Buffer.from(hashToken(t), 'hex');
  const have = Buffer.from(String(row?.riderTokenHash ?? ''), 'hex');
  if (!row || row.id !== a.id || have.length !== want.length || !timingSafeEqual(have, want)) return { state: 'NOT_FOUND' };
  if (row.status !== 'ON') return { state: 'CLOSED' };
  // Paid comes first: a rider waiting at the door must see it even near the end of the 48 hours.
  if (await paidVerified(client, a)) return Date.parse(row.riderLinkExpiresAt ?? '') > now ? { state: 'PAID' } : { state: 'EXPIRED' };
  if (!(Date.parse(row.riderLinkExpiresAt ?? '') > now)) return { state: 'EXPIRED' };
  if (a.status !== 'AWAITING_FUNDING') return { state: 'CLOSED' };
  if (!base) fail('LOOKUP_UNAVAILABLE', 'We couldn’t check this just now. Try again.');
  return { state: 'WAITING', amount: doorAmount(a), currency: a.currency ?? 'NGN', item: String(a.description ?? '').slice(0, 80), payUrl: doorPayUrl(base, a.id), expiresAt: row.riderLinkExpiresAt };
}
