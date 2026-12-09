/**
 * Edge-Del-Return, with the money rule decided for Nigeria (as on the big marketplaces: free returns for a wrong or
 * faulty item, the buyer pays when it was their choice). Cleer never pays the return courier.
 *  - The seller agreed to refund a problem the buyer reported (wrong, faulty, not as described, damaged): the seller pays
 *    the return courier, before it is booked. If they don't pay within RULES.returns.sellerPayMs, the buyer keeps the
 *    item and is refunded.
 *  - The buyer asked to cancel and the seller agreed: the buyer pays it, from what is refunded to them.
 * The held money goes back to the buyer when the seller confirms the item is back, or the courier's delivery scan does.
 * The seller can also let the buyer keep the item: the refund then goes out at once.
 */
import { moveAfterDispute, restoredDisputeHold } from './dispute-holds';
import { agreedCancelReason, CANCEL_NOT_ANSWERED } from './cancel';
import { createActivityRecord } from './activity.utils';
import { RULES } from './rules';

export type ReturnPayer = 'SELLER' | 'BUYER';

export function returnPayer(a: { senderId?: string | null; cancelRequestedById?: string | null }, agreedCancel: boolean): ReturnPayer {
  return agreedCancel && !!a.senderId && a.cancelRequestedById === a.senderId ? 'BUYER' : 'SELLER';
}

export function returnCaseAction(payer: ReturnPayer, hours: number) {
  return payer === 'SELLER'
    ? `Cleer books the return itself once the buyer asks: the seller pays the courier (a wrong or faulty item) and it is booked when they have; if they don't within ${hours} hours the buyer keeps the item and is refunded. The courier's delivery scan at the seller refunds the buyer. Step in only if a booking is unclear or the addresses are missing.`
    : `Cleer books the return itself once the buyer asks: the buyer pays the courier (they asked to cancel), taken from their refund as a "Return to sender" charge. The courier's delivery scan at the seller refunds the buyer. Step in only if a booking is unclear or the addresses are missing.`;
}

export type ReturnEnd = 'KEEP' | 'BACK' | 'SCAN' | 'UNPAID';
const WORDS: Record<ReturnEnd, { note: string; buyer: [string, string]; seller?: [string, string] }> = {
  KEEP: { note: 'Seller let the buyer keep the item', buyer: ['You can keep the item', 'The seller let you keep it, so nothing goes back. Your refund is on its way.'] },
  BACK: { note: 'Seller confirmed the item is back', buyer: ['The seller has the item back', 'Your refund is on its way from the money Cleer was holding.'] },
  SCAN: { note: 'The courier delivered the return to the seller', buyer: ['The item is back with the seller', 'The courier delivered it back. Your refund is on its way from the money Cleer was holding.'],
    seller: ['The returned item reached you', 'The courier delivered it back to you, so Cleer has refunded the buyer from the money it was holding.'] },
  UNPAID: { note: 'The return courier wasn’t paid in time: the buyer keeps the item', buyer: ['You can keep the item', 'The seller didn’t pay for the return courier in time, so you keep the item. Your refund is on its way.'],
    seller: ['The buyer keeps the item', `The return courier wasn’t paid within ${RULES.returns.sellerPayMs / 3_600_000} hours, so the buyer keeps the item and is refunded.`] },
};

/**
 * The end of a return: the buyer is refunded from the held money (less the payment fee and any return charge on them),
 * once. Only while the deal is still in this dispute waiting for the item.
 */
export async function refundAfterReturn(client: any, a: any, d: any, actor: string, how: ReturnEnd) {
  if (!d.awaitingReturn || a.status !== 'DISPUTED' || a.activeDisputeId !== d.id) return { ok: false as const };
  const now = new Date().toISOString();
  const cancelReason = d.reason === CANCEL_NOT_ANSWERED ? agreedCancelReason(a) : 'DISPUTE_BUYER';
  if (!(await moveAfterDispute(client, a, 'CANCELLED', { ...restoredDisputeHold(a, d), activeDisputeId: null, pendingDispute: null, statusReason: 'DISPUTE:REFUND_BUYER', cancelReason, cancelledAt: now, releaseEligibleAt: now }, actor))) return { ok: false as const };
  const w = WORDS[how];
  await client.models.Dispute.update({ id: d.id, status: 'RESOLVED', stage: 'DECIDED', decision: 'REFUND_BUYER', awaitingReturn: false, ...(how === 'SCAN' || how === 'BACK' ? { returnState: 'BACK' } : {}),
    decidedById: actor, decidedAt: now, decisionNote: w.note, lastUpdatedBy: actor } as any);
  if (a.senderId) await createActivityRecord(client, a.senderId, 'DISPUTE', w.buyer[0], w.buyer[1], a.id).catch(() => undefined);
  if (w.seller && a.recipientId) await createActivityRecord(client, a.recipientId, 'DISPUTE', w.seller[0], w.seller[1], a.id).catch(() => undefined);
  return { ok: true as const };
}
