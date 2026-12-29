import { randomBytes } from 'node:crypto';
import { fail } from './auth.utils';
import { moneyKobo } from './outflow-reservations';
import { listAll } from './list-all';
import { finalizeCancel } from './cancel';
import { closeReturnPayment, isReturnPayment } from './return-shipping';

/**
 * When a courier costs more than the buyer paid for delivery (or the buyer paid nothing for it), the seller pays the
 * difference into Cleer before the courier is booked. Cleer never books a courier on credit, so it is never left with
 * a courier bill nobody pays if the deal is later refunded.
 *
 * It is a small payment from the seller, tied to the item deal, held as delivery money:
 *  - when a courier is booked with it, the part the courier needed is spent on the courier (Cleer pays the courier
 *    from its courier account with it) and is never paid to anyone or refunded;
 *  - whatever the courier did not need, and the whole payment if no courier was booked with it, goes back to the seller
 *    when the item deal ends (minus the payment fee, which the seller pays like any payer).
 */
export const SELLER_PAY = 'DELIVERY_SELLER';
/** Card and transfer payments under this are not worth their fee; the leftover returns to the seller at the end. */
export const MIN_SELLER_PAYMENT_NGN = 100;
const PAID = ['FUNDED', 'IN_PROGRESS'];

/**
 * Every seller payment towards the courier on this deal, oldest first. A seller can pay twice when the price rose
 * again after their first payment: the second covers only the difference. The latest is also kept in
 * deliverySellerPaymentId (older deals have only that).
 */
export function sellerPaymentIds(parent: any): string[] {
  const list: string[] = Array.isArray(parent.deliverySellerPaymentIds) ? parent.deliverySellerPaymentIds.filter((x: unknown) => typeof x === 'string' && x) : [];
  if (parent.deliverySellerPaymentId && !list.includes(parent.deliverySellerPaymentId)) list.push(parent.deliverySellerPaymentId);
  return list;
}
export async function sellerPaymentsOf(client: any, parent: any) {
  const rows = await Promise.all(sellerPaymentIds(parent).map(async id => {
    const r = await client.models.Agreement.get({ id });
    if (r.errors?.length) fail('LOOKUP_FAILED');
    return r.data;
  }));
  return rows.filter(p => p && p.serviceKind === SELLER_PAY && p.deliveryParentAgreementId === parent.id);
}
export async function currentSellerPayment(client: any, parent: any) {
  if (!parent.deliverySellerPaymentId) return null;
  const r = await client.models.Agreement.get({ id: parent.deliverySellerPaymentId });
  if (r.errors?.length) fail('LOOKUP_FAILED');
  const p = r.data;
  return p && p.serviceKind === SELLER_PAY && p.deliveryParentAgreementId === parent.id ? p : null;
}
const usable = (p: any) => PAID.includes(p.status) && !p.payoutHold && !p.autoReleaseBlocked;

/** What the seller has paid towards a courier and has not used yet (all their payments together). */
export async function fundedSellerPayment(client: any, parent: any): Promise<number> {
  if (parent.deliverySellerPaymentUsed) return 0;
  const kobo = (await sellerPaymentsOf(client, parent)).filter(usable).reduce((sum, p) => sum + moneyKobo(p.amount), 0);
  return kobo / 100;
}

/**
 * Ask the seller to pay towards courier delivery on this deal: `gapNgn` is what the buyer's money doesn't cover.
 * Whatever they already paid and haven't used counts, so a second payment is only the difference. An earlier unpaid
 * request is replaced. After a booking used their payments, a new request starts afresh (the spent ones stay spent).
 */
export async function requestSellerPayment(client: any, parent: any, sellerId: string, gapNgn: number, courier: string) {
  if (parent.recipientId !== sellerId) fail('FORBIDDEN');
  const all = await sellerPaymentsOf(client, parent);
  const fresh = !!parent.deliverySellerPaymentUsed;
  const paid = fresh ? [] : all.filter(usable);
  const paidKobo = paid.reduce((sum, p) => sum + moneyKobo(p.amount), 0);
  const needKobo = moneyKobo(gapNgn) - paidKobo;
  if (needKobo <= 0) fail('SELLER_PAYMENT_ALREADY_PAID', 'What you already paid covers this courier. Book it.');
  for (const old of all.filter(p => p.status === 'AWAITING_FUNDING')) {
    const txs = await listAll<any>((nextToken) => client.models.Transaction.transactionsByAgreement({ agreementId: old.id }, { nextToken }));
    if (txs.some(t => t.status === 'PENDING' || t.status === 'SUCCESSFUL')) fail('SELLER_PAYMENT_BEING_PAID', 'Your earlier payment is still going through. Wait for it to finish.');
    await finalizeCancel(client, old, 'UNPAID', sellerId);
  }
  const charge = Math.max(needKobo, MIN_SELLER_PAYMENT_NGN * 100) / 100;
  const now = Date.now(), tag = randomBytes(5).toString('hex'), id = `dlv-seller-${parent.id}-${tag}`;
  const r = await client.models.Agreement.create({
    id, shortCode: `DLVPAY-${tag.toUpperCase()}`, amount: charge, currency: 'NGN', category: parent.category, disbursementType: 'ONE_TIME',
    description: `Courier delivery for ${parent.shortCode} (${courier})${paid.length ? ' – the difference' : ''}`, serviceKind: SELLER_PAY, deliveryParentAgreementId: parent.id,
    // All of it is delivery money: nothing is ever paid out to anyone as an item price.
    deliveryFee: charge, deliveryFeeState: 'QUOTED',
    initiatorId: sellerId, initiatorRole: 'SENDER', senderId: sellerId, recipientId: sellerId, participants: [sellerId],
    recipientAccountNumber: parent.recipientAccountNumber, recipientBankCode: parent.recipientBankCode, feeBearer: 'SENDER',
    status: 'AWAITING_FUNDING', acceptedAt: new Date(now).toISOString(), payBy: new Date(now + 24 * 3_600_000).toISOString(),
    deliveryMethod: 'DIGITAL', linkLocked: true, linkSingleUse: true, lastUpdatedBy: sellerId, createdAt: new Date(now).toISOString(),
  } as any);
  if (r.errors?.length || !r.data) fail('SELLER_PAYMENT_CREATE_FAILED', 'We could not set up the payment. Try again.');
  await client.models.Agreement.update({ id: parent.id, deliverySellerPaymentId: id, deliverySellerPaymentIds: [...paid.map(p => p.id), id], deliverySellerPaymentUsed: false, lastUpdatedBy: sellerId } as any);
  const saved = (await client.models.Agreement.get({ id })).data;
  if (!saved || saved.status !== 'AWAITING_FUNDING') fail('SELLER_PAYMENT_CREATE_FAILED', 'We could not set up the payment. Try again.');
  return saved;
}

/** A booking used `usedNgn` of the seller's payments: that part is spent on the courier, oldest payment first. */
export async function spendSellerPayment(client: any, parent: any, usedNgn: number) {
  let leftKobo = Math.max(0, Math.round(usedNgn * 100));
  for (const p of (await sellerPaymentsOf(client, parent)).filter(usable)) {
    const used = Math.min(moneyKobo(p.amount), leftKobo);
    leftKobo -= used;
    if (used > 0) await client.models.Agreement.update({ id: p.id, deliveryFeeState: 'BOOKED', deliveryBookedPrice: used / 100, lastUpdatedBy: 'DELIVERY_SELLER' } as any);
  }
}

/** The courier confirmed a cancellation before collecting, so its cost came back: the seller's payments are unused again. */
export async function unspendSellerPayment(client: any, parent: any) {
  for (const p of await sellerPaymentsOf(client, parent)) if (p.deliveryFeeState === 'BOOKED')
    await client.models.Agreement.update({ id: p.id, deliveryFeeState: 'QUOTED', deliveryBookedPrice: null, lastUpdatedBy: 'DELIVERY_SELLER' } as any);
}

/**
 * Follows each seller payment to its end. Called from the payout sweep.
 * Unpaid and no longer needed → cancelled. Paid, and the item deal has ended (released or cancelled), or it was
 * replaced → closed: what the courier used stays spent, the rest goes back to the seller.
 */
export async function advanceSellerPayments(client: any) {
  for (const status of ['AWAITING_FUNDING', ...PAID]) {
    const rows = (await listAll<any>(nextToken => client.models.Agreement.agreementsByServiceKind({ serviceKind: SELLER_PAY, status: { eq: status } }, { nextToken })))
      .filter(p => p.serviceKind === SELLER_PAY && p.status === status);
    for (const p of rows) {
      try {
        // A seller's payment for a return courier follows its dispute, not the item's delivery (return-shipping.ts).
        if (isReturnPayment(p)) { if (!p.payoutHold && !p.autoReleaseBlocked) await closeReturnPayment(client, p); continue; }
        const parent = (await client.models.Agreement.get({ id: p.deliveryParentAgreementId })).data;
        if (!parent || p.payoutHold || p.autoReleaseBlocked) continue;
        const mine = sellerPaymentIds(parent).includes(p.id);
        const parentDone = ['CANCELLED', 'REJECTED', 'RELEASED', 'PROCESSING_RELEASE'].includes(parent.status);
        if (status === 'AWAITING_FUNDING') {
          if (!mine || parentDone || parent.activeShipmentId) await finalizeCancel(client, p, 'UNPAID', SELLER_PAY);
          continue;
        }
        // Still waiting for the delivery it may pay for.
        if (mine && !parentDone) continue;
        // 'MUTUAL' keeps the spent courier part (deliveryKept) and the payment fee; the rest is refunded to the seller.
        await finalizeCancel(client, p, 'MUTUAL', SELLER_PAY);
      } catch { /* retried on the next sweep */ }
    }
  }
}
