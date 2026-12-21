import { RULES, deliveryFeeOf } from './rules';
import { fail } from './auth.utils';
import { finalizeCancel } from './cancel';
import { createActivityRecord } from './activity.utils';
import { kmBetween } from './rider-web';

/**
 * The extra for a second trip (CEO, 21 Dec 2026). When the buyer wants the rider to come again and the rider is more
 * than RULES.deliveryReturns.freeRedeliveryKm away, the buyer pays a share of the delivery fee first, as a second small
 * held payment to the rider (the same kind as the rider's fee, so the same payment and payout checks apply). The rider
 * only turns round once it is paid, and can always say no and take the parcel back instead.
 *  - Delivered with the buyer's code: the extra is paid to the rider with their fee.
 *  - The parcel goes back (the rider declined, or the second try failed): the buyer gets it all back, fee included.
 *  - Not paid within RULES.deliveryReturns.extraPayWaitMs: the request lapses and the parcel goes back as usual.
 * One per delivery: only one more try is ever allowed (maxAttempts).
 */
export const riderExtraId = (shipmentId: string) => `ride-extra-${shipmentId}`;
/** The extra for changing the address before the first try (rider-new-address.ts): its own record, so a later second trip can still have one. */
export const riderMoveId = (shipmentId: string) => `ride-extra-move-${shipmentId}`;
/** Whether an extra's id is one of this shipment's (the second trip's or the address change's). */
export const isExtraFor = (fee: any, shipmentId: string) => !!fee && [riderExtraId(shipmentId), riderMoveId(shipmentId)].includes(fee.id);
export const isRiderExtra = (fee: any) => !!fee && fee.serviceKind === 'RIDER_DELIVERY' && String(fee.id ?? '').startsWith('ride-extra-');
export const TRIP_NOT_MADE = 'TRIP_NOT_MADE';

/** The extra: a share of the delivery fee (or of the rider's fee when the buyer paid no delivery fee), whole naira. */
export function extraFor(parent: any, riderFee = 0): number {
  const base = deliveryFeeOf(parent) || (Number.isFinite(riderFee) && riderFee > 0 ? riderFee : 0);
  return Math.round(base * RULES.deliveryReturns.redeliveryExtraShare);
}

/** How far the rider is from the buyer, from the rider's last shared location. Null when either is unknown. */
export function riderKmFromBuyer(events: any[], buyerPin: any): number | null {
  const last = [...events].filter(e => e.type === 'LOCATION' && typeof e.lat === 'number' && typeof e.lng === 'number')
    .sort((a, b) => Date.parse(a.occurredAt ?? '') - Date.parse(b.occurredAt ?? '')).at(-1);
  return last ? kmBetween({ lat: last.lat, lng: last.lng }, buyerPin) : null;
}

export async function currentExtra(client: any, shipmentId: string, id = riderExtraId(shipmentId)) {
  const r = await client.models.Agreement.get({ id });
  if (r.errors?.length) fail('LOOKUP_FAILED');
  return isRiderExtra(r.data) && r.data.deliveryShipmentId === shipmentId ? r.data : null;
}

export type ExtraState = 'NONE' | 'AWAITING' | 'PAID' | 'ENDED';
export function extraState(fee: any): ExtraState {
  if (!fee) return 'NONE';
  if (['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED'].includes(fee.status)) return 'PAID';
  if (fee.status === 'AWAITING_FUNDING') return 'AWAITING';
  return 'ENDED';
}

/** Asks the buyer to pay the extra (once per delivery). The rider's fee deal gives where the rider is paid. */
export async function requestRiderExtra(client: any, parent: any, s: any, amount: number, move = false) {
  const id = move ? riderMoveId(s.id) : riderExtraId(s.id);
  const old = await currentExtra(client, s.id, id);
  if (old) return old;
  if (!parent.senderId || !s.riderUserId || !(amount >= 100)) fail('NO_EXTRA');
  const main = s.riderFeeAgreementId ? (await client.models.Agreement.get({ id: s.riderFeeAgreementId })).data : null;
  const now = Date.now();
  const r = await client.models.Agreement.create({ id, shortCode: `${move ? 'MOVE' : 'XTRA'}-${s.riderRef ?? ''}`.slice(0, 20), amount, currency: 'NGN',
    description: move ? `New delivery address for ${parent.shortCode ?? 'your order'}` : `Rider comes back for ${parent.shortCode ?? 'your order'}`, category: 'RIDER_DELIVERY', disbursementType: 'ONE_TIME',
    serviceKind: 'RIDER_DELIVERY', deliveryParentAgreementId: parent.id, deliveryShipmentId: s.id,
    initiatorId: parent.senderId, initiatorRole: 'SENDER', senderId: parent.senderId, recipientId: s.riderUserId, participants: [parent.senderId, s.riderUserId],
    recipientAccountNumber: main?.recipientAccountNumber ?? 'PENDING', recipientBankCode: main?.recipientBankCode ?? 'PENDING', feeBearer: 'SENDER',
    status: 'AWAITING_FUNDING', acceptedAt: new Date(now).toISOString(), payBy: new Date(now + RULES.deliveryReturns.extraPayWaitMs).toISOString(),
    deliveryMethod: 'DIGITAL', linkLocked: true, linkSingleUse: true, lastUpdatedBy: 'RIDER_EXTRA',
  });
  if (r.errors?.length || !r.data) {
    const again = await currentExtra(client, s.id, id);
    if (again) return again;
    fail('EXTRA_CREATE_FAILED');
  }
  const money = `₦${amount.toLocaleString('en-NG')}`, mins = Math.round(RULES.deliveryReturns.extraPayWaitMs / 60_000);
  const [heading, text] = move
    ? [`Pay ${money} for the new address`, `The new address is further than the rider can go for free. Pay ${money} within ${mins} minutes and the rider is sent there. If you don’t, it goes to the first address. You get it all back if they don’t deliver.`]
    : [`Pay ${money} so your rider comes back`, `Your rider is already on the way back to the seller. Pay ${money} within ${mins} minutes and they turn round. If you don’t, the parcel goes back. You get it all back if they don’t deliver.`];
  await createActivityRecord(client, parent.senderId, 'PAYMENT', heading, text, r.data.id).catch(() => undefined);
  return r.data;
}

/** The parcel went back (or the request lapsed): an unpaid extra ends, a paid one goes back to the buyer in full. */
export async function endRiderExtra(client: any, shipmentId: string, actor: string, which: 'both' | 'trip' | 'move' = 'both') {
  const ids = which === 'trip' ? [riderExtraId(shipmentId)] : which === 'move' ? [riderMoveId(shipmentId)] : [riderExtraId(shipmentId), riderMoveId(shipmentId)];
  for (const id of ids) await endExtraFee(client, await currentExtra(client, shipmentId, id), actor);
}
/** Ends one extra: an unpaid one lapses, a paid one goes back to the buyer in full. */
export async function endExtraFee(client: any, fee: any, actor: string) {
  if (!fee) return;
  if (fee.status === 'AWAITING_FUNDING') return finalizeCancel(client, fee, 'UNPAID', actor).catch(() => undefined);
  if (['FUNDED', 'IN_PROGRESS'].includes(fee.status)) {
    await finalizeCancel(client, fee, TRIP_NOT_MADE as any, actor);
    if (fee.senderId) await createActivityRecord(client, fee.senderId, 'PAYMENT', 'Your extra is coming back', 'The rider didn’t make the extra trip, so the extra you paid is coming back to you in full.', fee.id).catch(() => undefined);
  }
}
