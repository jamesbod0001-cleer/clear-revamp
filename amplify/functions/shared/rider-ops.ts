import { moveRiderShipment } from './rider-state';
import { getMessaging } from './providers/messaging-provider';
import { appendDeliveryEvent } from './proof-chain';
import { checkHandoverCode, checkSellerCode } from './handover-code';
import { createActivityRecord } from './activity.utils';
import { startInspection } from './inspection';
import { holdRelease } from './dispute-holds';
import { buyerForRider, newReturnCode } from './rider-web';
import { riderText } from './rider-texts';
import { riderFeeFunded, needsRiderBank } from './rider-payments';

/**
 * One rider step, the same whichever way the rider sends it: USSD, SMS, a call, the rider page or WhatsApp.
 *  1 Picked up (seller's code) · 2 On the way · 3 Delivered (buyer's code) · 4 Problem · 5 At the gate
 *  6 Couldn't deliver (reason) · 7 Buyer called, going again · 8 Back with the seller (seller's code)
 */
export async function applyRiderOp(client: any, s: any, op: string, arg: string | undefined, source: string, codeKey: string): Promise<string> {
  const { data: latest } = await client.models.Shipment.get({ id: s.id });
  const { data: agreement } = await client.models.Agreement.get({ id: s.agreementId });
  if (!latest || latest.riderPhone !== s.riderPhone || !agreement || agreement.activeShipmentId !== s.id || !['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(agreement.status!)) return 'Delivery updates are paused or closed. Refresh for the current status.';
  s = latest;
  if (s.riderDeclinedAt) return 'You passed on this job. The seller is choosing another rider.';
  if (s.riderFeeAgreementId && !await riderFeeFunded(client, s)) return 'Wait: your delivery fee hasn’t been paid yet. Don’t pick up.';
  if (op === '1' && s.status !== 'BOOKED') return 'Pickup is already recorded or this delivery has moved on.';
  if (['2', '3', '5', '6'].includes(op) && !['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'].includes(s.status)) return 'Record pickup first, or refresh for the current delivery status.';
  if (['7', '8'].includes(op) && s.status !== 'RETURNING') return 'This delivery is not on its way back.';
  if (op === '2' && s.status === 'OUT_FOR_DELIVERY') return 'Status: already on the way.';
  const actor = `RIDER:${s.riderPhone}`;
  switch (op) {
    case '1':
      // The seller's pickup code proves the rider is collecting this parcel. SMS: PICKUP <ref> <code>.
      if (s.pickupCodeHash && !(arg ?? '').trim()) return `Pickup needs the seller’s 4-digit code. Ask the seller for it${source === 'RIDER_SMS' ? `, then reply PICKUP ${s.riderRef} and the code` : ' and try again'}.`;
      if (s.pickupCodeHash) {
        const check = await checkSellerCode(client, s, arg ?? '', codeKey);
        if (check === 'LOCKED') return SELLER_CODE_LOCKED;
        if (check !== 'OK') return 'That pickup code doesn’t match. Ask the seller for the code.';
      }
      await moveRiderShipment(client, s, 'PICKED_UP');
      await appendDeliveryEvent(client, s, { type: 'PICKED_UP', source, actorId: actor, ...(s.pickupCodeHash ? { note: 'Seller’s 4-digit code accepted' } : {}) });
      await createActivityRecord(client, s.buyerId, 'DELIVERY', 'Rider picked up your item', `${s.riderName ?? 'The rider'} is on the way.`, s.agreementId);
      // A rider without the page (basic phone, or working by SMS, USSD or a call) is texted where to deliver.
      if (source !== 'RIDER_WEB' || (s.riderPhoneType && s.riderPhoneType !== 'SMART')) {
        const to = await buyerForRider(client, agreement, s, codeKey).catch(() => null);
        if (to && (to.address || to.phone)) {
          const text = riderText(s.riderLang, 'drop', { ref: s.riderRef ?? '', who: to.name ?? 'the buyer', address: to.address ? `, ${to.address.slice(0, 110)}` : '', call: to.phone ? ` Call ${to.phone}` : '' });
          await getMessaging().sendSms(s.riderPhone, text).catch(() => undefined);
        }
      }
      return 'Pickup recorded. Thank you.';
    case '2':
      await moveRiderShipment(client, s, 'OUT_FOR_DELIVERY');
      await appendDeliveryEvent(client, s, { type: 'OUT_FOR_DELIVERY', source, actorId: actor });
      return 'Status: on the way.';
    case '3': {
      const result = await checkHandoverCode(client, s, arg ?? '', codeKey);
      if (result === 'EXPIRED') return 'The delivery code expired. Ask the buyer to get a new one in Cleer.';
      if (result === 'LOCKED') return 'Too many wrong codes. Try again in 30 minutes.';
      if (result === 'WRONG') {
        await appendDeliveryEvent(client, s, { type: 'ISSUE', source, actorId: actor, note: 'Wrong delivery code (rider)' });
        return 'That code doesn’t match. Ask the receiver to check their Cleer app.';
      }
      const now = new Date().toISOString();
      await moveRiderShipment(client, s, 'DELIVERED', { deliveredAt: now });
      await appendDeliveryEvent(client, s, { type: 'CODE_CONFIRMED', source, actorId: actor, note: 'Buyer’s 6-digit code accepted' });
      const { data: ag } = await client.models.Agreement.get({ id: s.agreementId });
      if (ag) await startInspection(client, ag, actor, { deliveryMethod: s.method }); // v6 shared rules
      // A fee still waiting for a bank: the rider is told how much is theirs and where to add it (the link comes by SMS).
      const fee = s.riderFeeAgreementId ? (await client.models.Agreement.get({ id: s.riderFeeAgreementId })).data : null;
      if (source !== 'RIDER_WEB' && source !== 'RIDER_WHATSAPP' && needsRiderBank(fee)) return `Delivered. Thank you. Add your bank to get your ₦${Number(fee.amount).toLocaleString('en-NG')}. We’ll text you the link.`;
      return source === 'RIDER_WEB' || source === 'RIDER_WHATSAPP' ? 'Delivered. Code confirmed.' : 'Delivered. Thank you.';
    }
    case '4': {
      const note = ({ '1': 'Buyer not answering', '2': 'Wrong address', '3': 'Item damaged', '4': 'Other problem' } as any)[arg ?? ''] ?? arg ?? 'Problem reported';
      await appendDeliveryEvent(client, s, { type: 'ISSUE', source, actorId: actor, note });
      // Both sides hear about it, and Cleer staff see it, not only the seller's feed.
      await createActivityRecord(client, s.sellerId, 'DELIVERY', 'Rider reported a problem', note, s.agreementId);
      await createActivityRecord(client, s.buyerId, 'DELIVERY', 'Rider reported a problem', `${note}. Call your rider if you can help.`, s.agreementId);
      await client.models.Shipment.update({ id: s.id, issueOpenAt: new Date().toISOString() } as any).catch(() => undefined);
      await client.models.ExceptionCase.create({ kind: 'OTHER', severity: 'LOW', status: 'OPEN', agreementId: s.agreementId, userId: s.sellerId, summary: `Rider reported: ${note}`.slice(0, 300),
        suggestedAction: 'Check with the rider and the seller. If the delivery cannot go ahead, the rider can mark it as not delivered.', createdAt: new Date().toISOString() } as any).catch(() => undefined);
      return 'Problem recorded. The seller and the buyer have been told.';
    }
    case '5': {
      // At the buyer's gate or door: the buyer is alerted in the app and by text, so a gate man or a phone on silent
      // doesn't leave the rider waiting.
      // Straight from pickup to the gate (no "on the way" tap): the parcel is out for delivery first, in one step.
      if (['PICKED_UP', 'IN_TRANSIT'].includes(s.status)) {
        await moveRiderShipment(client, s, 'OUT_FOR_DELIVERY');
        await appendDeliveryEvent(client, s, { type: 'OUT_FOR_DELIVERY', source, actorId: actor });
      }
      await appendDeliveryEvent(client, s, { type: 'AT_DOOR', source, actorId: actor });
      await createActivityRecord(client, s.buyerId, 'DELIVERY', 'Your rider is at the gate', `${s.riderName ?? 'Your rider'} is outside. Check the item before you give your code.`, s.agreementId);
      const { data: b } = await client.models.User.get({ id: s.buyerId });
      // A number the buyer's account no longer holds gets no text: it would reach someone else.
      if (b?.phoneNumber && b.isPhoneVerified !== false) await getMessaging().sendSms(b.phoneNumber, `Cleer: your rider ${s.riderName ?? ''} is at your gate with your parcel. Check it before you give your code.`.replace('  ', ' ')).catch(() => undefined);
      return 'The buyer has been told you are at the gate.';
    }
    case '6': {
      // Couldn't deliver. The money stays held, the buyer gets an hour to call the rider, then the parcel goes back.
      const reason = ({ UNREACHABLE: 'Buyer not picking up', REFUSED: 'Buyer refused the item', WRONG_ADDRESS: 'Wrong address', ITEM_PROBLEM: 'Problem with the item' } as any)[(arg ?? '').toUpperCase()] ?? 'Could not deliver';
      // The pickup code is replaced first: the rider knows it, so it must not be what ends the return.
      await newReturnCode(client, s, codeKey);
      await moveRiderShipment(client, s, 'RETURNING', { issueOpenAt: new Date().toISOString() });
      await appendDeliveryEvent(client, s, { type: 'NOT_DELIVERED', source, actorId: actor, note: reason });
      const { data: ag } = await client.models.Agreement.get({ id: s.agreementId });
      if (ag) await holdRelease(client, ag, 'DELIVERY_FAILED', actor).catch(() => undefined);
      await createActivityRecord(client, s.buyerId, 'DELIVERY', 'The rider couldn’t deliver', `${reason}. Call ${s.riderName ?? 'the rider'} on ${s.riderPhone} within the hour, or the parcel goes back to the seller. Your money stays held.`, s.agreementId);
      await createActivityRecord(client, s.sellerId, 'DELIVERY', 'The rider couldn’t deliver', `${reason}. If the buyer doesn’t call within the hour, the rider brings it back to you. Your delivery screen shows a new 4-digit code: give it to the rider only when the item is in your hands, or tap “Item is back with me”.`, s.agreementId);
      await client.models.ExceptionCase.create({ kind: 'RETURN_REVIEW', severity: 'MEDIUM', status: 'OPEN', agreementId: s.agreementId, userId: s.sellerId, summary: `Rider couldn’t deliver: ${reason}`,
        suggestedAction: 'Find out who caused it. Buyer unreachable, wrong address or refused without cause: the buyer pays the trip back (use a split so the seller is repaid from the buyer’s refund). Item wrong or damaged: the seller pays it. Then arrange a new delivery or cancel. Cleer pays nothing.', createdAt: new Date().toISOString() } as any).catch(() => undefined);
      // The buyer who isn't picking up gets a call from Cleer too, so the rider isn't the only one trying.
      const calling = (arg ?? '').toUpperCase() === 'UNREACHABLE' && await callBuyer(client, s);
      return calling ? RIDER_CALLING_BUYER : `Recorded. Wait up to an hour for the buyer to call you, then take it back to the seller.`;
    }
    case '7':
      // The buyer called back: the rider goes again.
      await moveRiderShipment(client, s, 'OUT_FOR_DELIVERY');
      await appendDeliveryEvent(client, s, { type: 'OUT_FOR_DELIVERY', source, actorId: actor, note: 'Going again after the buyer called' });
      await createActivityRecord(client, s.buyerId, 'DELIVERY', 'Your rider is coming again', `${s.riderName ?? 'Your rider'} is bringing your item again.`, s.agreementId);
      return 'Back on the way to the buyer.';
    case '8': {
      // Back with the seller: the seller's new 4-digit code (issued when the return started, never the pickup code the
      // rider already typed) proves the parcel is back in their hands.
      if (!s.pickupCodeHash) return 'Ask the seller to tap “Item is back with me” in Cleer.';
      if (!(arg ?? '').trim()) return 'Ask the seller for their 4-digit code and type it.';
      const check = await checkSellerCode(client, s, arg ?? '', codeKey);
      if (check === 'LOCKED') return SELLER_CODE_LOCKED;
      if (check !== 'OK') return 'That code doesn’t match. Ask the seller for the new 4-digit code on their delivery screen.';
      await moveRiderShipment(client, s, 'RETURNED', { issueOpenAt: s.issueOpenAt ?? new Date().toISOString() });
      await appendDeliveryEvent(client, s, { type: 'RETURNED', source, actorId: actor, note: 'Seller’s code typed by the rider' });
      await createActivityRecord(client, s.sellerId, 'DELIVERY', 'Your item is back with you', `${s.riderName ?? 'The rider'} brought it back and typed your code. Cleer will help you sort out what happens next.`, s.agreementId);
      await createActivityRecord(client, s.buyerId, 'DELIVERY', 'Your item went back to the seller', 'The rider couldn’t deliver it. Your money stays held while Cleer and the seller sort out what happens next.', s.agreementId);
      return 'Parcel returned. Thank you.';
    }
    default: return 'Unknown option.';
  }
}

const SELLER_CODE_LOCKED = 'Too many wrong codes. Wait 30 minutes, then ask the seller for the code again.';

/** What a couldn't-deliver reply starts with when Cleer is calling the buyer, so the chat and page can say so. */
export const RIDER_CALLING_BUYER = 'Recorded. We’re calling the buyer now. If they call you, go again. If not, take it back to the seller.';

/** One call to a buyer the rider can't reach, with the rider's number. Best effort: false if no call was placed. */
async function callBuyer(client: any, s: any) {
  try {
    const { data: b } = await client.models.User.get({ id: s.buyerId });
    if (!b?.phoneNumber || b.isPhoneVerified === false) return false;
    const rider = String(s.riderPhone ?? '').replace(/^\+234/, '0').split('').join(' ');
    await getMessaging().callWithMessage(b.phoneNumber, `This is Cleer. Your rider is at your address with your parcel but couldn’t reach you. Call your rider on ${rider} within the hour, or the parcel goes back to the seller.`);
    return true;
  } catch { return false; }
}
