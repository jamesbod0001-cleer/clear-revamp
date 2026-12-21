import { appendDeliveryEvent } from './proof-chain';
import { isRiderExtra, isExtraFor, endExtraFee, riderExtraId } from './rider-extra';
import { movedTo } from './rider-new-address';
import { getMessaging } from './providers/messaging-provider';
import { riderText } from './rider-texts';
import { issueRiderLink } from './rider-link';
import { createHash } from 'node:crypto';
import { fail } from './auth.utils';
import { moneyKobo } from './outflow-reservations';
import { moveAgreement } from './agreement-state';
import { updateAgreementIf } from './conditional-update';
import { listAll } from './list-all';
import { finalizeCancel } from './cancel';
import { HELD_DELIVERY, heldFeeBacked, heldForRider, paidFromHeld, releaseHeldDelivery } from './held-rider-fee';

export const externalRiderId = (phone: string) => `rider-${createHash('sha256').update(phone).digest('hex')}`;
export const riderFeeId = (shipmentId: string) => `ride-fee-${shipmentId}`;
const FUNDED = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED'];
const UNPAID_FEE = ['AWAITING_RECIPIENT', 'AWAITING_FUNDING'];
const NOT_PICKED_UP = ['CREATED', 'BOOKED', 'CANCELLED', 'FAILED'];
export async function riderPayee(client: any, phone: string, registeredId?: string) {
  if (!registeredId) {
    const matches = await client.models.User.userByPhone({phoneNumber:phone});
    if (matches.errors?.length) fail('LOOKUP_FAILED');
    const verified = matches.data.filter((u:any) => u.isPhoneVerified === true && ['NIN','BUSINESS'].includes(u.kycTier) && !['FROZEN','CLOSED'].includes(u.accountStatus));
    if (verified.length > 1) fail('RIDER_VERIFICATION_REQUIRED');
    if (!verified.length) return externalRiderId(phone);
    registeredId = verified[0].id;
  }
  const r = await client.models.User.get({ id: registeredId });
  if (r.errors?.length || !r.data || r.data.phoneNumber !== phone || !r.data.isPhoneVerified || !['NIN', 'BUSINESS'].includes(r.data.kycTier) || ['FROZEN', 'CLOSED'].includes(r.data.accountStatus)) fail('RIDER_VERIFICATION_REQUIRED');
  return r.data.id as string;
}
/** The requester alone accepts and funds this separate service escrow. Never deduct from item principal. */
export async function createRiderFee(client: any, parent: any, shipment: any, payerId: string, amount: number, accepted: boolean, payeeId: string, opts: { fromHeld?: boolean } = {}) {
  if (!(parent.participants ?? []).includes(payerId)) fail('FORBIDDEN');
  // Paid from the buyer's delivery money: only the seller of that deal, and never more than is held.
  if (opts.fromHeld && (parent.recipientId !== payerId || moneyKobo(amount) > moneyKobo(heldForRider(parent)))) fail('RIDER_FEE_OVER_HELD', 'The rider’s fee can’t be more than the delivery money the buyer paid.');
  if (accepted !== true || moneyKobo(amount) < 10000 || amount >= parent.amount + 1_000_000) fail('FEE_ACCEPTANCE_REQUIRED', 'Accept the delivery fee (minimum ₦100).');
  if (payerId === payeeId) fail('SELF_PAYMENT', 'You can’t be the rider on your own delivery. Enter the rider’s own phone number.');
  const id = riderFeeId(shipment.id), old = await client.models.Agreement.get({ id });
  if (old.errors?.length) fail('LOOKUP_FAILED');
  if (old.data) {
    if (old.data.senderId !== payerId || old.data.amount !== amount || old.data.recipientId !== payeeId || (old.data.riderFeeSource === HELD_DELIVERY) !== !!opts.fromHeld) fail('FEE_CONFLICT');
    return old.data;
  }
  const r = await client.models.Agreement.create({ id, shortCode: `RIDE-${shipment.riderRef}`, amount, currency: 'NGN',
    description: `Delivery fee for ${parent.shortCode}`, category: 'RIDER_DELIVERY', disbursementType: 'ONE_TIME',
    serviceKind: 'RIDER_DELIVERY', deliveryParentAgreementId: parent.id, deliveryShipmentId: shipment.id,
    initiatorId: payerId, initiatorRole: 'SENDER', senderId: payerId, recipientId: payeeId, participants: [payerId, payeeId],
    recipientAccountNumber: 'PENDING', recipientBankCode: 'PENDING', feeBearer: 'SENDER',
    status: 'AWAITING_RECIPIENT', acceptBy: new Date(Date.now() + 48 * 3600000).toISOString(),
    deliveryMethod: 'DIGITAL', linkLocked: true, linkSingleUse: true, lastUpdatedBy: payerId,
    ...(opts.fromHeld ? { riderFeeSource: HELD_DELIVERY } : {}),
  });
  if (r.errors?.length || !r.data) fail('FEE_CREATE_FAILED');
  return r.data;
}
/**
 * The rider accepts the fee with one tap: no ID or bank yet. The fee can then be paid and the rider can pick up.
 * Identity and a bank account in the rider's own name are asked after delivery, before any payout (setRiderFeeBank).
 */
export async function acceptRiderFeeOnly(client: any, shipment: any) {
  const fee = (await client.models.Agreement.get({ id: shipment.riderFeeAgreementId })).data;
  if (!fee || fee.serviceKind !== 'RIDER_DELIVERY' || fee.deliveryShipmentId !== shipment.id || fee.recipientId !== shipment.riderUserId) fail('NO_RIDER_PAYMENT');
  const payee = shipment.riderUserId ? (await client.models.User.get({ id: shipment.riderUserId })).data : null;
  if (payee && ['FROZEN', 'CLOSED'].includes(payee.accountStatus)) fail('ACCOUNT_RESTRICTED');
  if (fee.acceptedAt) return fee;
  if (fee.status !== 'AWAITING_RECIPIENT') fail('FEE_LOCKED');
  const now = new Date().toISOString();
  // A rider paid before goes on being paid to the same verified account: they aren't asked for it again.
  const bank = needsRiderBank(fee) ? await savedRiderBank(client, payee, fee.id) : null;
  const toBank = bank ? { recipientAccountNumber: bank.accountNumber, recipientBankCode: bank.bankCode } : {};
  // Paid from the buyer's delivery money: there is nothing for anyone to pay in, so accepting secures it at once.
  if (paidFromHeld(fee)) {
    const parent = (await client.models.Agreement.get({ id: fee.deliveryParentAgreementId })).data;
    if (!heldFeeBacked(parent, fee)) fail('FEE_LOCKED', 'The delivery money for this job is no longer held. Ask the seller to check the deal.');
    if (!await moveAgreement(client, fee, 'FUNDED', { acceptedAt: now, ...toBank }, shipment.riderUserId)) fail('CHANGED');
    return { ...fee, status: 'FUNDED', acceptedAt: now, ...toBank };
  }
  if (!await moveAgreement(client, fee, 'AWAITING_FUNDING', { acceptedAt: now, payBy: new Date(Date.now()+48*3600000).toISOString(), ...toBank }, shipment.riderUserId)) fail('CHANGED');
  return { ...fee, status: 'AWAITING_FUNDING', acceptedAt: now, ...toBank };
}
/**
 * The bank a rider's last paid-to fee went to, when it is still theirs and they are still verified: so the next fee goes
 * straight there. Null for a new rider, an unverified or frozen one, or an account no longer on their name.
 */
export async function savedRiderBank(client: any, payee: any, exceptFeeId?: string): Promise<{ accountNumber: string; bankCode: string; bankName?: string } | null> {
  if (!payee?.id || !['NIN', 'BUSINESS'].includes(payee.kycTier) || ['FROZEN', 'CLOSED'].includes(payee.accountStatus)) return null;
  const listing = client.models.Agreement.agreementsBySellerAndDate;
  if (typeof listing !== 'function') return null;
  const { data } = await listing({ recipientId: payee.id }, { sortDirection: 'DESC', limit: 50 }).catch(() => ({ data: [] }));
  const last = (data ?? []).find((a: any) => a.id !== exceptFeeId && a.serviceKind === 'RIDER_DELIVERY' && /^\d{10}$/.test(a.recipientAccountNumber ?? '') && a.recipientBankCode);
  if (!last) return null;
  const dest = (await client.models.PayoutDestination.get({ accountNumber: last.recipientAccountNumber, bankCode: last.recipientBankCode })).data;
  if (!dest || dest.userId !== payee.id) return null;
  return { accountNumber: last.recipientAccountNumber, bankCode: last.recipientBankCode, bankName: dest.bankName ?? undefined };
}
/** Fee states in which the rider may still add (or, before payment, set) the bank the fee is paid to. */
// PROCESSING_RELEASE is here for a fee that reached payout before the rider added a bank: it waits on hold for one.
export const BANK_OPEN = ['AWAITING_RECIPIENT', 'AWAITING_FUNDING', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE'];
export const needsRiderBank = (fee: any) => !!fee && fee.serviceKind === 'RIDER_DELIVERY' && !/^\d{10}$/.test(fee.recipientAccountNumber ?? '');
/**
 * Points the fee at a verified bank account of the rider's own. Before acceptance this also accepts the fee (the old
 * one-step flow). Afterwards it fills in the account once, while the fee is unpaid: never re-points a set account.
 */
export async function setRiderFeeBank(client: any, shipment: any, payeeId: string, accountNumber: string, bankCode: string) {
  const fee = (await client.models.Agreement.get({ id: shipment.riderFeeAgreementId })).data;
  const user = (await client.models.User.get({ id: payeeId })).data;
  const destination = (await client.models.PayoutDestination.get({ accountNumber, bankCode })).data;
  if (!fee || fee.recipientId !== payeeId || !user || !['NIN', 'BUSINESS'].includes(user.kycTier) || ['FROZEN', 'CLOSED'].includes(user.accountStatus) || !destination || destination.userId !== payeeId) fail('RIDER_VERIFICATION_REQUIRED');
  if (fee.recipientAccountNumber === accountNumber && fee.recipientBankCode === bankCode) return fee;
  if (!needsRiderBank(fee) || !BANK_OPEN.includes(fee.status)) fail('PAYEE_LOCKED');
  if (fee.status === 'AWAITING_RECIPIENT') {
    const now = new Date().toISOString();
    // Paid from the buyer's delivery money: accepting with a bank secures it at once, as accepting without one does.
    const held = paidFromHeld(fee);
    if (held && !heldFeeBacked((await client.models.Agreement.get({ id: fee.deliveryParentAgreementId })).data, fee)) fail('FEE_LOCKED', 'The delivery money for this job is no longer held. Ask the seller to check the deal.');
    const to = held ? 'FUNDED' : 'AWAITING_FUNDING';
    if (!await moveAgreement(client, fee, to, { acceptedAt: now, ...(held ? {} : { payBy: new Date(Date.now()+48*3600000).toISOString() }), recipientAccountNumber: accountNumber, recipientBankCode: bankCode }, payeeId)) fail('CHANGED');
    return { ...fee, status: to, acceptedAt: now, recipientAccountNumber: accountNumber, recipientBankCode: bankCode };
  }
  // A fee held only because it had no account to be sent to is freed by the account arriving. Any other hold stays.
  const freed = fee.status === 'PROCESSING_RELEASE' && fee.payoutHold === true && fee.payoutHoldReason === 'PAYOUT_FAILED'
    ? { payoutHold: false, payoutHoldReason: null } : {};
  const ok = await updateAgreementIf(client, { id: fee.id, recipientAccountNumber: accountNumber, recipientBankCode: bankCode, ...freed, lastUpdatedBy: payeeId },
    { recipientAccountNumber: { eq: fee.recipientAccountNumber ?? 'PENDING' }, status: { eq: fee.status } });
  if (!ok) fail('CHANGED');
  return { ...fee, recipientAccountNumber: accountNumber, recipientBankCode: bankCode };
}
export async function riderFeeFunded(client: any, shipment: any) {
  if (!shipment.riderFeeAgreementId) return true; // Existing unpaid/manual arrangements retain their original behavior.
  const r = await client.models.Agreement.get({ id: shipment.riderFeeAgreementId });
  if (r.errors?.length) fail('LOOKUP_FAILED');
  const a = r.data;
  // Paid from the buyer's delivery money: the item deal must still hold that money (or have set it aside for this fee).
  if (paidFromHeld(a) && !heldFeeBacked((await client.models.Agreement.get({ id: shipment.agreementId })).data, a)) return false;
  return !!a && a.serviceKind === 'RIDER_DELIVERY' && a.deliveryShipmentId === shipment.id && a.deliveryParentAgreementId === shipment.agreementId && a.senderId === shipment.orderedById && a.recipientId === shipment.riderUserId && !!a.acceptedAt && FUNDED.includes(a.status) && !a.autoReleaseBlocked && !a.payoutHold;
}
/**
 * Ends a rider fee when its delivery ends before pickup. Unpaid fees are cancelled; a paid fee goes back to the payer
 * (their choice, so the payment fee is kept as for any buyer-chosen cancellation). After pickup only a dispute can.
 */
export async function endRiderFee(client: any, shipment: any, actor: string, pickedUp = !NOT_PICKED_UP.includes(shipment.status)) {
  if (!shipment.riderFeeAgreementId) return 'NONE';
  const r = await client.models.Agreement.get({ id: shipment.riderFeeAgreementId });
  if (r.errors?.length) fail('LOOKUP_FAILED');
  const fee = r.data;
  if (!fee || fee.serviceKind !== 'RIDER_DELIVERY' || fee.deliveryShipmentId !== shipment.id) return 'NONE';
  if (['CANCELLED', 'REJECTED'].includes(fee.status)) return 'ENDED';
  if (UNPAID_FEE.includes(fee.status)) { await finalizeCancel(client, fee, 'UNPAID', actor); return 'CANCELLED'; }
  if (pickedUp || !['FUNDED', 'IN_PROGRESS'].includes(fee.status)) fail('MUST_DISPUTE', 'The rider has already picked up. Report a problem on the rider fee instead.');
  // Paid from the buyer's delivery money: nobody paid into this fee, so there is nothing to refund. The money simply
  // stays with the item deal, unspent, and goes back to the buyer when that deal ends.
  if (paidFromHeld(fee)) { await finalizeCancel(client, fee, 'UNPAID', actor); await releaseHeldDelivery(client, fee); return 'CANCELLED'; }
  await finalizeCancel(client, fee, 'MUTUAL', actor);
  return 'REFUNDED';
}

/** A separate fee cannot be released using a generic client status change or a fabricated completion. */
export async function riderServiceDelivered(client: any, fee: any) {
  if (fee.serviceKind !== 'RIDER_DELIVERY') return true;
  const s = await client.models.Shipment.get({ id: fee.deliveryShipmentId });
  const a = await client.models.Agreement.get({ id: fee.deliveryParentAgreementId });
  if (s.errors?.length || a.errors?.length) fail('LOOKUP_FAILED');
  const shipment = s.data, parent = a.data;
  // The extra for a second trip (rider-extra.ts) is paid by the buyer and earned only when the parcel is delivered.
  const extra = isRiderExtra(fee);
  if (extra ? (!isExtraFor(fee, shipment?.id ?? '') || shipment.riderUserId !== fee.recipientId || fee.senderId !== parent?.senderId || shipment.agreementId !== parent?.id)
    : (!shipment || !parent || shipment.riderFeeAgreementId !== fee.id || shipment.riderUserId !== fee.recipientId || shipment.orderedById !== fee.senderId || shipment.agreementId !== parent.id)) return false;
  // A rider who couldn't deliver and brought the parcel back to the seller did the trip: they are paid. Who ends up
  // carrying that cost (the buyer for an avoidable failure, else the seller who ordered the rider) is settled between
  // buyer and seller on the item deal; never by holding back the rider's pay, and never by Cleer.
  if (shipment.status === 'RETURNED') return !extra;
  if (parent.activeShipmentId !== shipment.id || !['DELIVERED','CONFIRMED'].includes(shipment.status)) return false;
  const events = await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: shipment.id }, { nextToken }));
  // The buyer's code typed at the door proves the rider did the job. A later dispute about the item, or a hold on the
  // seller's payout, is between buyer and seller: the rider is paid regardless.
  if (events.some(e => e.agreementId === parent.id && e.type === 'CODE_CONFIRMED')) return true;
  // Without the code, the buyer's own confirmation counts, but only while nothing about the deal is in question.
  if (parent.status === 'DISPUTED' || parent.autoReleaseBlocked || parent.payoutHold) return false;
  return events.some(e => e.agreementId === parent.id
    && e.type === 'BUYER_CONFIRMED' && (e.actorId === parent.senderId || !!parent.trustedPersonId && e.source === 'TRUSTED_PERSON' && e.actorId === `TRUSTED:${parent.trustedPersonId}`));
}
/** A rider shipment waits in CREATED until its fee is accepted and funded; only then can the rider record pickup. */
export async function bookFundedRiderShipment(client: any, shipment: any) {
  if (shipment.method !== 'RIDER' || shipment.status !== 'CREATED' || !shipment.riderFeeAgreementId) return shipment;
  if (!await riderFeeFunded(client, shipment)) return shipment;
  const r = await client.graphql({ query: `mutation RiderFeeBooked($input: UpdateShipmentInput!, $condition: ModelShipmentConditionInput) { updateShipment(input: $input, condition: $condition) { id status } }`, variables: {
    input: { id: shipment.id, status: 'BOOKED' }, condition: { status: { eq: 'CREATED' }, riderFeeAgreementId: { eq: shipment.riderFeeAgreementId } },
  } });
  if (r.errors?.length || !r.data?.updateShipment) {
    const latest = (await client.models.Shipment.get({ id: shipment.id })).data;
    if (!latest) fail('LOOKUP_FAILED');
    return latest;
  }
  // Buyer and seller see it in the delivery's timeline (RWA-Everyone): once, because only one caller wins the move to BOOKED.
  await appendDeliveryEvent(client, shipment, { type: 'RIDER_FEE_SECURED', source: 'SYSTEM', note: 'Held safely until the parcel is delivered' }).catch(() => undefined);
  // The rider no longer waits in silence: they are told the fee is secured and they can go and collect.
  try { await getMessaging().sendSms(shipment.riderPhone, riderText(shipment.riderLang, 'secured', { ref: shipment.riderRef ?? '' })); } catch { /* the page shows it too */ }
  return { ...shipment, status: 'BOOKED' };
}
/** True once the rider has collected the item, judged from the proof chain rather than the (possibly cancelled) status. */
async function riderPickedUp(client: any, shipment: any) {
  if (!NOT_PICKED_UP.includes(shipment.status)) return true;
  const events = await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: shipment.id }, { nextToken }));
  return events.some(e => ['PICKED_UP', 'OUT_FOR_DELIVERY', 'CODE_CONFIRMED', 'DELIVERED'].includes(e.type));
}

/** Fees whose delivery can no longer happen: the item agreement ended, or the delivery was cancelled/failed/replaced. */
/** Rider fees in one status, via the serviceKind index (never a sweep of every agreement in that status). */
const feesIn = async (client: any, status: string) =>
  (await listAll<any>(nextToken => client.models.Agreement.agreementsByServiceKind({ serviceKind: 'RIDER_DELIVERY', status: { eq: status } }, { nextToken })))
    .filter(f => f.serviceKind === 'RIDER_DELIVERY' && f.status === status);

/** Fees whose delivery can no longer happen: the item agreement ended, or the delivery was cancelled/failed/replaced. Returns ended fee ids. */
async function endAbandonedRiderFees(client: any, open: any[]) {
  const ended = new Set<string>();
  for (const fee of open) {
    try {
      const s = (await client.models.Shipment.get({ id: fee.deliveryShipmentId })).data;
      const parent = (await client.models.Agreement.get({ id: fee.deliveryParentAgreementId })).data;
      if (!s || !parent) continue;
      const abandoned = ['CANCELLED', 'FAILED'].includes(s.status) || ['CANCELLED', 'REJECTED'].includes(parent.status) || parent.activeShipmentId !== s.id;
      if (!abandoned) continue;
      const pickedUp = await riderPickedUp(client, s);
      if (pickedUp && !UNPAID_FEE.includes(fee.status)) continue; // the rider worked: staff/dispute decide
      await endRiderFee(client, s, 'RIDER_FEE_SWEEP', pickedUp);
      ended.add(fee.id);
    } catch { /* a changed fee is retried on the next sweep */ }
  }
  return ended;
}

export async function advanceRiderFees(client: any, codeKey = '') {
  const [awaitingRider, awaitingFunding, funded, inProgress, ready] = await Promise.all(
    ['AWAITING_RECIPIENT', 'AWAITING_FUNDING', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].map(status => feesIn(client, status)));
  // Extras for a second trip end on their own rules (rider-extra.ts): lapsed unpaid, or the parcel went back.
  for (const fee of [...awaitingFunding, ...funded, ...inProgress].filter(isRiderExtra)) {
    try {
      const s = (await client.models.Shipment.get({ id: fee.deliveryShipmentId })).data;
      const lapsed = fee.status === 'AWAITING_FUNDING' && Date.parse(fee.payBy ?? '') <= Date.now();
      if (lapsed || !s || ['RETURNED', 'CANCELLED', 'FAILED'].includes(s.status)) await endExtraFee(client, fee, 'RIDER_EXTRA_SWEEP');
      // A paid change of address before the first try: applied now and the rider texted the new street, so a rider on
      // SMS or USSD (who never opens the page) hears it within one run (rider-new-address.ts).
      else if (codeKey && isExtraFor(fee, s.id) && fee.id !== riderExtraId(s.id) && ['FUNDED', 'IN_PROGRESS'].includes(fee.status)) await movedTo(client, s, codeKey);
    } catch { /* retried on the next sweep */ }
  }
  const ended = await endAbandonedRiderFees(client, [...awaitingRider, ...awaitingFunding, ...funded, ...inProgress].filter(f => !isRiderExtra(f)));
  // A paid fee stays FUNDED (no delivery of its own moves it to IN_PROGRESS), so both states are swept.
  // One fee's lookup failure must not abort the sweep (or the payout run that calls it); it is retried next run.
  for (const fee of [...funded, ...inProgress]) if (!ended.has(fee.id) && !fee.autoReleaseBlocked && !fee.payoutHold) {
    try {
      if (await riderServiceDelivered(client, fee) && await moveAgreement(client, fee, 'READY_FOR_RELEASE', { releaseEligibleAt: new Date().toISOString() }, 'RIDER_DELIVERY'))
        ready.push({ ...fee, status: 'READY_FOR_RELEASE' });
    } catch { /* retried on the next sweep */ }
  }
  for (const fee of ready) if (!fee.autoReleaseBlocked && !fee.payoutHold) {
    try {
      if (!await riderServiceDelivered(client, fee)) continue;
      // Earned, but the rider hasn't added a bank yet: the fee waits for them (it is theirs, never the payer's or Cleer's).
      if (needsRiderBank(fee)) { await chaseRiderBank(client, fee); continue; }
      await updateAgreementIf(client, { id: fee.id, status: 'PROCESSING_RELEASE', lastUpdatedBy: 'RIDER_DELIVERY' }, { status: { eq: 'READY_FOR_RELEASE' } });
    }
    catch { /* retried on the next sweep */ }
  }
}

const DAY = 86_400_000;
/** Reminders to a rider who earned a fee but hasn't added a bank: at once, after 3 days and after 14; staff after 30. */
const BANK_CHASE: [string, number][] = [['RIDER_BANK_0', 0], ['RIDER_BANK_3', 3], ['RIDER_BANK_14', 14]];
export async function chaseRiderBank(client: any, fee: any, now = Date.now()) {
  const since = Date.parse(fee.releaseEligibleAt ?? '') || now;
  const sent: string[] = Array.isArray(fee.remindersSent) ? [...fee.remindersSent] : [];
  const due = BANK_CHASE.filter(([key, days]) => !sent.includes(key) && now - since >= days * DAY).map(([key]) => key);
  const staff = !sent.includes('RIDER_BANK_STAFF') && now - since >= 30 * DAY;
  if (!due.length && !staff) return;
  // Record the reminders first: the payout run is one at a time, so a reminder is never sent twice.
  const claimed = [...sent, ...due, ...(staff ? ['RIDER_BANK_STAFF'] : [])];
  if (!await updateAgreementIf(client, { id: fee.id, remindersSent: claimed }, { status: { eq: fee.status } })) return;
  const s = (await client.models.Shipment.get({ id: fee.deliveryShipmentId })).data;
  if (!s?.riderPhone) return;
  if (due.length) {
    try {
      const link = await issueRiderLink(client, s);
      await getMessaging().sendSms(s.riderPhone, riderText(s.riderLang, 'bank', { ref: s.riderRef ?? '', fee: `₦${Number(fee.amount).toLocaleString('en-NG')}`, link }));
    } catch { /* the page asks too; the next reminder tries again */ }
  }
  if (staff) await client.models.ExceptionCase.create({ kind: 'OTHER', severity: 'LOW', status: 'OPEN', agreementId: fee.id, userId: fee.recipientId,
    summary: `Rider ${s.riderRef ?? ''} delivered but hasn’t added a bank for 30 days (fee ₦${fee.amount})`,
    suggestedAction: 'Call the rider and help them add a bank account in their own name on their link. The fee stays theirs; it is never returned to the payer for this reason.',
    createdAt: new Date(now).toISOString() });
}
