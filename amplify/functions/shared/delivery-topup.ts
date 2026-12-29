import { randomBytes } from 'node:crypto';
import { fail } from './auth.utils';
import { moneyKobo } from './outflow-reservations';
import { moveAgreement } from './agreement-state';
import { updateAgreementIf } from './conditional-update';
import { listAll } from './list-all';
import { finalizeCancel } from './cancel';

/**
 * When courier prices rise after the buyer has paid, the seller may ask the buyer for the difference.
 * It is a second, small escrow payment from the buyer, tied to the item deal, held as delivery money:
 *  - when the dearer courier is booked, the part it needs is spent on the courier straight away (Cleer pays the
 *    courier from its courier account with it), so nothing is booked on credit and nothing is taken from a payout;
 *  - whatever the courier did not need goes back to the buyer when the item deal ends;
 *  - if it was never used, it goes back to the buyer, fee included (the seller asked for it).
 */
export const TOPUP = 'DELIVERY_TOPUP';
export const MIN_TOPUP_NGN = 100;
const PAID = ['FUNDED', 'IN_PROGRESS'];
const OPEN = ['AWAITING_FUNDING', ...PAID, 'READY_FOR_RELEASE'];
const SELLER_FAULT = ['SELLER_CANCEL', 'SELLER_NO_DELIVERY', 'DISPUTE_BUYER', 'PROHIBITED'];

export async function currentTopUp(client: any, parent: any) {
  if (!parent.deliveryTopUpAgreementId) return null;
  const r = await client.models.Agreement.get({ id: parent.deliveryTopUpAgreementId });
  if (r.errors?.length) fail('LOOKUP_FAILED');
  const t = r.data;
  return t && t.serviceKind === TOPUP && t.deliveryParentAgreementId === parent.id ? t : null;
}

/** Money the buyer has already paid towards a dearer courier and that is still theirs to use. */
export async function fundedTopUp(client: any, parent: any): Promise<number> {
  const t = await currentTopUp(client, parent);
  return t && PAID.includes(t.status) && !t.payoutHold && !t.autoReleaseBlocked && !parent.deliveryTopUpUsed ? t.amount : 0;
}

/** The buyer won't pay the extra courier cost: the request ends and the seller picks another way. */
export async function declineTopUp(client: any, parent: any, buyerId: string) {
  if (parent.senderId !== buyerId) fail('FORBIDDEN');
  const old = await currentTopUp(client, parent);
  if (!old || old.status !== 'AWAITING_FUNDING') fail('NO_TOPUP', 'There is no extra delivery cost waiting for you.');
  const txs = await listAll<any>((nextToken) => client.models.Transaction.transactionsByAgreement({ agreementId: old!.id }, { nextToken }));
  if (txs.some(t => t.status === 'PENDING' || t.status === 'SUCCESSFUL')) fail('TOPUP_BEING_PAID', 'A payment for it has started, so it can’t be declined now.');
  await finalizeCancel(client, old, 'UNPAID', buyerId);
}

export async function requestTopUp(client: any, parent: any, sellerId: string, amount: number, courier: string) {
  if (parent.recipientId !== sellerId || !parent.senderId) fail('FORBIDDEN');
  if (parent.deliveryFeeState !== 'QUOTED' || !(parent.deliveryFee > 0)) fail('NO_PAID_DELIVERY', 'The buyer has not paid for courier delivery on this deal.');
  if (moneyKobo(amount) < MIN_TOPUP_NGN * 100) fail('TOPUP_TOO_SMALL', `The difference is under ₦${MIN_TOPUP_NGN}. Pay it yourself when you book.`);
  const old = await currentTopUp(client, parent);
  if (old && PAID.includes(old.status)) fail('TOPUP_ALREADY_PAID', 'The buyer already paid an extra amount. Book with an option it covers, or pay the rest yourself when you book.');
  if (old && old.status === 'AWAITING_FUNDING') {
    const txs = await listAll<any>((nextToken) => client.models.Transaction.transactionsByAgreement({ agreementId: old.id }, { nextToken }));
    if (txs.some(t => t.status === 'PENDING' || t.status === 'SUCCESSFUL')) fail('TOPUP_BEING_PAID', 'The buyer is paying the earlier request. Wait for it to finish.');
    await finalizeCancel(client, old, 'UNPAID', sellerId);
  }
  // Random, so two requests in the same millisecond can never share an id.
  const now = Date.now(), tag = randomBytes(5).toString('hex'), id = `dlv-topup-${parent.id}-${tag}`;
  const r = await client.models.Agreement.create({
    id, shortCode: `TOPUP-${tag.toUpperCase()}`, amount, currency: 'NGN', category: parent.category, disbursementType: 'ONE_TIME',
    description: `Extra delivery cost for ${parent.shortCode} (${courier})`, serviceKind: TOPUP, deliveryParentAgreementId: parent.id,
    initiatorId: sellerId, initiatorRole: 'RECIPIENT', senderId: parent.senderId, recipientId: sellerId, participants: [parent.senderId, sellerId],
    recipientAccountNumber: parent.recipientAccountNumber, recipientBankCode: parent.recipientBankCode, feeBearer: 'SENDER',
    status: 'AWAITING_FUNDING', acceptedAt: new Date(now).toISOString(), payBy: new Date(now + 24 * 3_600_000).toISOString(),
    deliveryMethod: 'DIGITAL', linkLocked: true, linkSingleUse: true, lastUpdatedBy: sellerId, createdAt: new Date(now).toISOString(),
  });
  if (r.errors?.length || !r.data) fail('TOPUP_CREATE_FAILED', 'We could not send the request. Try again.');
  await client.models.Agreement.update({ id: parent.id, deliveryTopUpAgreementId: id, lastUpdatedBy: sellerId } as any);
  // Read it back: the reply to a create can leave fields out, and the caller shows this to both people.
  const saved = (await client.models.Agreement.get({ id })).data;
  if (!saved || saved.status !== 'AWAITING_FUNDING') fail('TOPUP_CREATE_FAILED', 'We could not send the request. Try again.');
  return saved;
}

/**
 * Follows each top-up to its ending. Called from the payout sweep.
 * Used: when the item deal ends, what the courier used stays spent and the rest goes back to the buyer (if the deal
 * ended through the seller's fault, the buyer gets it all back and the seller owes it, as with the delivery fee).
 * Never used → back to the buyer; the seller asked for it, so the buyer loses no fee.
 */
export async function advanceTopUps(client: any) {
  for (const status of OPEN) {
    const rows = (await listAll<any>(nextToken => client.models.Agreement.agreementsByServiceKind({ serviceKind: TOPUP, status: { eq: status } }, { nextToken })))
      .filter(t => t.serviceKind === TOPUP && t.status === status);
    for (const t of rows) {
      try {
        const parent = (await client.models.Agreement.get({ id: t.deliveryParentAgreementId })).data;
        if (!parent || t.payoutHold || t.autoReleaseBlocked) continue;
        const mine = parent.deliveryTopUpAgreementId === t.id;
        const parentEnded = ['CANCELLED', 'REJECTED'].includes(parent.status), parentReleased = ['PROCESSING_RELEASE', 'RELEASED'].includes(parent.status);
        if (status === 'AWAITING_FUNDING') {
          if (!mine || parentEnded || parentReleased || parent.deliveryFeeState !== 'QUOTED') await finalizeCancel(client, t, 'UNPAID', 'DELIVERY_TOPUP');
          continue;
        }
        const used = mine && parent.deliveryTopUpUsed === true;
        if (!parentEnded && !parentReleased && mine) continue;
        // Older top-ups already on their way to the seller under the earlier rule finish that way.
        if (status === 'READY_FOR_RELEASE') {
          if (parentReleased && used && !t.deliveryFeeState) await updateAgreementIf(client, { id: t.id, status: 'PROCESSING_RELEASE', lastUpdatedBy: 'DELIVERY_TOPUP' }, { status: { eq: 'READY_FOR_RELEASE' } });
          continue;
        }
        const reason = used && !(parentEnded && SELLER_FAULT.includes(parent.cancelReason)) ? 'MUTUAL' : 'SELLER_CANCEL';
        await finalizeCancel(client, t, reason, 'DELIVERY_TOPUP');
      } catch { /* retried on the next sweep */ }
    }
  }
}

/**
 * Marks the top-up as used by a booking: the part the courier needed is spent on it, to the kobo. The rest stays the
 * buyer's and goes back to them when the item deal ends.
 */
export async function useTopUp(client: any, parent: any, neededNgn: number) {
  const t = await currentTopUp(client, parent);
  if (!t || !PAID.includes(t.status)) return 0;
  const usedKobo = Math.min(moneyKobo(t.amount), Math.max(0, Math.round(neededNgn * 100)));
  await client.models.Agreement.update({ id: parent.id, deliveryTopUpUsed: true } as any);
  await client.models.Agreement.update({ id: t.id, deliveryFee: t.amount, deliveryFeeState: 'BOOKED', deliveryBookedPrice: usedKobo / 100, lastUpdatedBy: 'DELIVERY_TOPUP' } as any);
  return usedKobo / 100;
}

/**
 * The booking that used the top-up was cancelled with the courier before pickup, so its cost was given back.
 * The extra is the buyer's again: the next booking may use it, and if none does it returns to the buyer.
 * Returns false when the record could not be changed; the top-up then still counts as used, and staff must look.
 */
export async function releaseTopUp(client: any, parent: any): Promise<boolean> {
  if (parent.deliveryTopUpUsed !== true) return true;
  const freed = await client.models.Agreement.update({ id: parent.id, deliveryTopUpUsed: false } as any);
  if (freed.errors?.length || !freed.data) return false;
  const t = await currentTopUp(client, parent);
  if (t && PAID.includes(t.status) && t.deliveryFeeState) {
    await client.models.Agreement.update({ id: t.id, deliveryFee: null, deliveryFeeState: null, lastUpdatedBy: 'DELIVERY_TOPUP' } as any);
  }
  return true;
}
