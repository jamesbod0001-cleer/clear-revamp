import { fail } from './auth.utils';
import { toKobo, fromKobo } from './money';
import { listAll } from './list-all';

/**
 * Extra amounts a courier bills after booking. Each one is put on the person who caused it, never on Cleer:
 *  - the seller, for a parcel heavier or bigger than declared, or a courier turned away at pickup;
 *  - the buyer, for a second delivery attempt or a return when they could not be reached.
 * Staff record them from the courier's bill and may assign the other party when the facts say so.
 */
export const CHARGE_KINDS = { REWEIGH: 'SELLER', WASTED_TRIP: 'SELLER', REDELIVERY: 'BUYER', RETURN: 'BUYER' } as const;
export type ChargeKind = keyof typeof CHARGE_KINDS;
export const CHARGE_LABELS: Record<ChargeKind, string> = {
  REWEIGH: 'Courier re-weigh charge', WASTED_TRIP: 'Courier wasted-trip charge', REDELIVERY: 'Second delivery attempt', RETURN: 'Return to sender',
};

export async function recordDeliveryCharge(client: any, p: { agreement: any; shipment: any; kind: string; amount: number; payer?: string; ref: string }) {
  const kind = p.kind as ChargeKind;
  if (!Object.hasOwn(CHARGE_KINDS, kind)) fail('INVALID_CHARGE', 'Choose the kind of courier charge.');
  if (!(p.amount > 0) || p.amount > 500_000 || toKobo(p.amount) !== Math.round(p.amount * 100)) fail('INVALID_CHARGE', 'Enter the amount the courier billed.');
  if (!/^[A-Za-z0-9_-]{3,60}$/.test(p.ref ?? '')) fail('INVALID_CHARGE', 'Enter the courier’s bill or waybill reference.');
  if (!p.shipment || p.shipment.agreementId !== p.agreement.id || p.shipment.method !== 'COURIER') fail('INVALID_CHARGE', 'This deal has no courier delivery.');
  const payer = p.payer === 'BUYER' || p.payer === 'SELLER' ? p.payer : CHARGE_KINDS[kind];
  const id = `DCH-${p.shipment.id}-${kind}-${p.ref}`;
  if (payer === 'SELLER') {
    const sellerId = p.agreement.recipientId;
    if (!sellerId) fail('INVALID_CHARGE', 'This deal has no seller.');
    // No debts: a seller's charge is settled from this deal's own payout. Once that has gone there is nothing to take it from.
    const paid = await listAll<any>(nextToken => client.models.Payout.list({ filter: { agreementId: { eq: p.agreement.id } }, nextToken }));
    if (['RELEASED', 'CANCELLED', 'REJECTED'].includes(p.agreement.status) || paid.some(x => !x.milestoneId && ['PENDING', 'SUCCESSFUL'].includes(x.status))) {
      fail('DEAL_SETTLED', 'This deal’s money has already gone out, so the charge can’t be taken from it. Ask the seller to pay the courier’s bill directly.');
    }
    const made = await client.models.FeeRecovery.create({ id, sellerId, sellerIds: [sellerId], agreementId: p.agreement.id, amount: p.amount, reason: `DELIVERY_${kind}`, status: 'OPEN', createdAt: new Date().toISOString() });
    if (made.errors?.length) fail('CHARGE_EXISTS', 'This charge is already recorded.');
    return { id, payer, userId: sellerId };
  }
  // The buyer's charge is taken from any money going back to them on this deal. What that cannot cover goes to staff.
  const seen = String(p.agreement.deliveryChargeRefs ?? '').split(',').filter(Boolean);
  if (seen.includes(id)) fail('CHARGE_EXISTS', 'This charge is already recorded.');
  const total = fromKobo(toKobo(Number(p.agreement.deliveryChargesBuyer ?? 0)) + toKobo(p.amount));
  await client.models.Agreement.update({ id: p.agreement.id, deliveryChargesBuyer: total, deliveryChargeRefs: [...seen, id].join(',') });
  return { id, payer, userId: p.agreement.senderId };
}

/** What is still owed by the buyer for courier charges on this deal. */
export const buyerChargesOf = (a: any): number => {
  const owed = Number(a?.deliveryChargesBuyer ?? 0), taken = Number(a?.deliveryChargesTaken ?? 0);
  return Number.isFinite(owed) && owed > taken ? fromKobo(toKobo(owed) - toKobo(Number.isFinite(taken) ? taken : 0)) : 0;
};
