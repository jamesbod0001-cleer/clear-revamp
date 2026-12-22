import { moveRiderShipment } from './rider-state';
import { currentExtra, extraFor, extraState, requestRiderExtra, riderKmFromBuyer } from './rider-extra';
import { atDoorSince, attemptsFailed, makeReturnCode, parcelBack, returnCodeLive, shipmentEvents } from './rider-return';
import { RULES } from './rules';
import { CLEER_CALLED_NOTE, UNREACHABLE_REASON, WRONG_ADDRESS_REASON } from './rider-trip-back';
import { newAddressSince, declineMove, BEFORE_FIRST_TRY } from './rider-new-address';
import { callsReady, getMessaging } from './providers/messaging-provider';
import { keepCallScript } from './call-script';
import { appendDeliveryEvent } from './proof-chain';
import { checkHandoverCode, checkSellerCode } from './handover-code';
import { createActivityRecord } from './activity.utils';
import { startInspection } from './inspection';
import { holdRelease } from './dispute-holds';
import { buyerForRider } from './rider-web';
import { riderText, smsReplyTo } from './rider-texts';
import { riderFeeFunded, needsRiderBank } from './rider-payments';
import { pickupStopped } from './wrong-rider';

/**
 * One rider step, the same whichever way the rider sends it: USSD, SMS, a call, the rider page or WhatsApp.
 *  1 Picked up (seller's code) · 2 On the way · 3 Delivered (buyer's code) · 4 Problem · 5 At the gate
 *  6 Couldn't deliver (reason) · 7 Buyer called, going again · 8 Back with the seller (seller's code)
 *  9 Can't go to the address the buyer changed to: deliver to the first one (rider-new-address.ts)
 */
export async function applyRiderOp(client: any, s: any, op: string, arg: string | undefined, source: string, codeKey: string): Promise<string> {
  const { data: latest } = await client.models.Shipment.get({ id: s.id });
  const { data: agreement } = await client.models.Agreement.get({ id: s.agreementId });
  if (!latest || latest.riderPhone !== s.riderPhone || !agreement || agreement.activeShipmentId !== s.id || !['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(agreement.status!)) return 'Delivery updates are paused or closed. Refresh for the current status.';
  s = latest;
  if (s.riderDeclinedAt) return 'You passed on this job. The seller is choosing another rider.';
  if (s.riderFeeAgreementId && !await riderFeeFunded(client, s)) return 'Wait: your delivery fee hasn’t been paid yet. Don’t pick up.';
  if (op === '1' && s.status !== 'BOOKED') return 'Pickup is already recorded or this delivery has moved on.';
  // The seller said the person collecting is not the rider on the job (wrong-rider.ts): nobody records this pickup.
  if (op === '1' && pickupStopped(await shipmentEvents(client, s.id))) return 'This pickup was stopped by the seller. Cleer support will contact you.';
  if (['2', '3', '5', '6'].includes(op) && !['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'].includes(s.status)) return 'Record pickup first, or refresh for the current delivery status.';
  if (['7', '8'].includes(op) && s.status !== 'RETURNING') return 'This delivery is not on its way back.';
  if (op === '2' && s.status === 'OUT_FOR_DELIVERY') return 'Status: already on the way.';
  if (op === '9' && !BEFORE_FIRST_TRY.includes(s.status)) return 'There is no address change to answer on this delivery.';
  const actor = `RIDER:${s.riderPhone}`;
  switch (op) {
    case '1':
      // The seller's pickup code proves the rider is collecting this parcel. SMS: PICKUP <ref> <code>.
      if (s.pickupCodeHash && !(arg ?? '').trim()) return `Pickup needs the seller’s 4-digit code. Ask the seller for it${source === 'RIDER_SMS' ? `, then text ${smsWord()}PICKUP ${s.riderRef} and the code` : ' and try again'}.`;
      if (s.pickupCodeHash) {
        // Counted: with no limit, all 10,000 codes could simply be tried.
        const check = await checkSellerCode(client, s, arg ?? '', codeKey);
        if (check === 'LOCKED') return 'Too many wrong codes. Wait 30 minutes, then ask the seller for the code again.';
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
          await quietly(() => getMessaging().sendSms(s.riderPhone, text));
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
      if (ag) await startInspection(client, ag, actor, { deliveryMethod: s.method, codeUsed: true }); // the buyer's code was just accepted
      // A fee still waiting for a bank: the rider is told how much is theirs and where to add it (the link comes by SMS).
      const fee = s.riderFeeAgreementId ? (await client.models.Agreement.get({ id: s.riderFeeAgreementId })).data : null;
      if (source !== 'RIDER_WEB' && source !== 'RIDER_WHATSAPP' && needsRiderBank(fee)) return `Delivered. Thank you. Add your bank to get your ₦${Number(fee.amount).toLocaleString('en-NG')}. We’ll text you the link.`;
      return source === 'RIDER_WEB' || source === 'RIDER_WHATSAPP' ? 'Delivered. Code confirmed.' : 'Delivered. Thank you.';
    }
    case '4': {
      // Before pickup (prototype v2, rider page): the seller isn't there or the parcel isn't ready, or the rider can't go
      // on. No money moves: a job whose fee was accepted is only handed to another rider by Cleer (rider-web 'decline').
      const BEFORE: Record<string, [string, string, string]> = {
        SELLER_NOT_READY: ['Seller not here, or parcel not ready', 'Your rider is waiting for you', 'Your rider is at the pickup and the parcel isn’t ready, or nobody is there. Get it ready, or call your rider.'],
        RIDER_CANT_GO: ['Rider can’t do this job (bike broke down)', 'Your rider can’t do this job', 'Your rider can’t go on with this job. Cleer is arranging another rider and will contact you. Nothing has been paid out.'],
      };
      const before = BEFORE[(arg ?? '').toUpperCase()];
      if (before) {
        if (!['BOOKED', 'CREATED'].includes(s.status)) return 'This is for problems before pickup. Use “I couldn’t deliver” once you have the parcel.';
        await appendDeliveryEvent(client, s, { type: 'ISSUE', source, actorId: actor, note: before[0] });
        await createActivityRecord(client, s.sellerId, 'DELIVERY', before[1], before[2], s.agreementId);
        await client.models.ExceptionCase.create({ kind: 'OTHER', severity: (arg ?? '').toUpperCase() === 'RIDER_CANT_GO' ? 'MEDIUM' : 'LOW', status: 'OPEN', agreementId: s.agreementId, userId: s.sellerId, summary: `Rider before pickup: ${before[0]}`,
          suggestedAction: (arg ?? '').toUpperCase() === 'RIDER_CANT_GO'
            ? 'The rider can’t go on. Hand the job back so the seller can choose another rider; the rider fee, if paid in, goes back to whoever paid it.'
            : 'Call the seller. If the parcel can’t be ready today, agree a new pickup time with the rider, or hand the job back.', createdAt: new Date().toISOString() } as any).catch(() => undefined);
        return (arg ?? '').toUpperCase() === 'RIDER_CANT_GO' ? 'Thank you for telling us. Cleer will arrange another rider. Don’t collect the parcel.' : 'The seller has been told you are waiting. Wait 10 minutes. If it is still not ready, tap Help again.';
      }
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
      if (b?.phoneNumber && b.isPhoneVerified !== false) {
        await quietly(() => getMessaging().sendSms(b.phoneNumber, `Cleer: your rider ${s.riderName ?? ''} is at your gate with your parcel. Check it before you give your code.`.replace('  ', ' ')));
        // A call too, at once: a phone on silent or a gate man shouldn't leave the rider waiting (CEO, 21 Dec 2026).
        const rider = String(s.riderPhone ?? '').replace(/^\+234/, '0').split('').join(' ');
        await quietly(() => callWithScript(client, b.phoneNumber, `This is Cleer. Your rider is at your gate with your parcel. Please come out now, or call your rider on ${rider}.`, codeKey));
      }
      const wait = Math.round(RULES.deliveryReturns.doorWaitMs / 60_000);
      return `The buyer has been told${callsReady() ? ' and Cleer is calling them' : ''}. If they don’t come out in ${wait} minutes, you can take it back.`;
    }
    case '6': {
      if ((arg ?? '').toUpperCase() === 'UNREACHABLE') {
        const since = atDoorSince(await shipmentEvents(client, s.id)), wait = RULES.deliveryReturns.doorWaitMs;
        if (since == null) return `Go to the buyer’s gate and tap “I’m at the gate” first.${callsReady() ? ' Cleer calls the buyer for you.' : ''}`;
        const left = since + wait - Date.now();
        if (left > 0) return `Wait at the gate a little longer${callsReady() ? ': Cleer is calling the buyer' : ' and call the buyer'}. “Buyer not picking up” opens in ${Math.max(1, Math.ceil(left / 60_000))} minute${left > 60_000 ? 's' : ''}.`;
      }
      // Couldn't deliver. The money stays held, the buyer gets an hour to call the rider, then the parcel goes back.
      const reason = ({ UNREACHABLE: UNREACHABLE_REASON, REFUSED: 'Buyer refused the item', WRONG_ADDRESS: WRONG_ADDRESS_REASON, ITEM_PROBLEM: 'Problem with the item' } as any)[(arg ?? '').toUpperCase()] ?? 'Could not deliver';
      await moveRiderShipment(client, s, 'RETURNING', { issueOpenAt: new Date().toISOString() });
      await appendDeliveryEvent(client, s, { type: 'NOT_DELIVERED', source, actorId: actor, note: reason });
      // A new code the rider has never seen: the seller shows it only once the parcel is back with them.
      await makeReturnCode(client, s, codeKey).catch(() => false);
      const { data: ag } = await client.models.Agreement.get({ id: s.agreementId });
      if (ag) await holdRelease(client, ag, 'DELIVERY_FAILED', actor).catch(() => undefined);
      await createActivityRecord(client, s.buyerId, 'DELIVERY', 'The rider couldn’t deliver', `${reason}. Call ${s.riderName ?? 'the rider'} on ${s.riderPhone} within the hour, or the parcel goes back to the seller. Wrong address? Send the right one in Cleer, or reply CHANGE ADDRESS on WhatsApp. Your money stays held.`, s.agreementId);
      await createActivityRecord(client, s.sellerId, 'DELIVERY', 'The rider couldn’t deliver', `${reason}. If the buyer doesn’t call within the hour, the rider brings it back to you. When it’s in your hands, check it, then show the rider the return code in Cleer.`, s.agreementId);
      await client.models.ExceptionCase.create({ kind: 'RETURN_REVIEW', severity: 'MEDIUM', status: 'OPEN', agreementId: s.agreementId, userId: s.sellerId, summary: `Rider couldn’t deliver: ${reason}`,
        suggestedAction: 'Find out who caused it. Buyer unreachable, wrong address or refused without cause: the buyer pays the trip back (use a split so the seller is repaid from the buyer’s refund). Item wrong or damaged: the seller pays it. Then arrange a new delivery or cancel. Cleer pays nothing.', createdAt: new Date().toISOString() } as any).catch(() => undefined);
      // The buyer who isn't picking up gets a call from Cleer too, so the rider isn't the only one trying.
      const calling = (arg ?? '').toUpperCase() === 'UNREACHABLE' && await callBuyer(client, s, codeKey);
      // Kept in the proof chain: a trip back is only charged to a buyer Cleer itself tried to reach (rider-trip-back.ts).
      if (calling) await appendDeliveryEvent(client, s, { type: 'ADMIN_NOTE', source: 'SYSTEM', note: CLEER_CALLED_NOTE }).catch(() => undefined);
      return calling ? RIDER_CALLING_BUYER : `Recorded. Wait up to an hour for the buyer to call you, then take it back to the seller.`;
    }
    case '7':
      // The buyer called back: the rider goes again, but only while attempts are left (CEO: two in all).
      if (attemptsFailed(await shipmentEvents(client, s.id)) >= RULES.deliveryReturns.maxAttempts)
        return 'This was the last try. Take the parcel back to the seller.';
      {
        // Further than the free distance from the buyer: the buyer pays the extra first (rider-extra.ts).
        const evs = await shipmentEvents(client, s.id), buyerPin = s.dropoff ?? null;
        const km = riderKmFromBuyer(evs, buyerPin);
        const fee = await currentExtra(client, s.id), state = extraState(fee);
        // An extra already asked for (also for a new address the map couldn't place) must be paid whatever the distance.
        if (state !== 'NONE' || (km != null && km > RULES.deliveryReturns.freeRedeliveryKm && agreement)) {
          const riderFee = s.riderFeeAgreementId ? Number((await client.models.Agreement.get({ id: s.riderFeeAgreementId })).data?.amount ?? 0) : 0;
          const amount = fee?.amount ?? extraFor(agreement, riderFee);
          const money = `₦${Number(amount).toLocaleString('en-NG')}`;
          if (state === 'ENDED') return 'The buyer didn’t pay for the extra trip. Take the parcel back to the seller.';
          if (state === 'NONE') {
            if (!(amount >= 100)) return 'Back on the way? Call Cleer first: the extra for this trip couldn’t be worked out.';
            await requestRiderExtra(client, agreement, s, amount);
            return `You are ${km} km away, so the buyer pays ${money} extra first. Keep heading back to the seller; this page tells you if they pay, then you choose.`;
          }
          if (state === 'AWAITING') return `Waiting for the buyer to pay ${money} extra. Keep heading back to the seller until they do.`;
        }
      }
      {
        // To the new address the buyer gave, if they gave one since the failed try (rider-new-address.ts).
        const moved = newAddressSince(await shipmentEvents(client, s.id));
        await moveRiderShipment(client, s, 'OUT_FOR_DELIVERY');
        await appendDeliveryEvent(client, s, { type: 'OUT_FOR_DELIVERY', source, actorId: actor, note: moved ? 'Going to the new address the buyer gave' : 'Going again after the buyer called' });
        await createActivityRecord(client, s.buyerId, 'DELIVERY', moved ? 'Your rider is going to your new address' : 'Your rider is coming again',
          `${s.riderName ?? 'Your rider'} is bringing your item ${moved ? 'to the new address you gave' : 'again'}.`, s.agreementId);
        return moved ? 'On the way to the new address. It’s on your page with the map.' : 'Back on the way to the buyer.';
      }
    case '8': {
      // The seller's return code proves the parcel is back. The pickup code the rider typed earlier never works here.
      if (!returnCodeLive(await shipmentEvents(client, s.id))) return 'Ask the seller to tap “Item is back with me” in Cleer.';
      if (!(arg ?? '').trim()) return 'Ask the seller for their 4-digit return code when you hand the parcel back.';
      const check = await checkSellerCode(client, s, arg ?? '', codeKey);
      if (check === 'LOCKED') return 'Too many wrong codes. Wait 30 minutes, or ask the seller to tap “Item is back with me” in Cleer.';
      if (check !== 'OK') return 'That return code doesn’t match. Ask the seller for the code in their Cleer app.';
      await moveRiderShipment(client, s, 'RETURNED', { issueOpenAt: s.issueOpenAt ?? new Date().toISOString() });
      await parcelBack(client, s, agreement, actor, source);
      await createActivityRecord(client, s.sellerId, 'DELIVERY', 'Parcel back with you', `${s.riderName ?? 'The rider'} confirmed the return with your code.`, s.agreementId).catch(() => undefined);
      return 'Return confirmed. Thank you.';
    }
    case '9':
      // Every rider can say no to a changed address, not only on the page: SMS NOADDRESS, USSD or voice 9, WhatsApp.
      try { return (await declineMove(client, s, codeKey, actor, source)).message; }
      catch (e: any) { return String(e?.message ?? '').split('|')[1] || 'The buyer hasn’t changed the address.'; }
    default: return 'Unknown option.';
  }
}

/**
 * A text or call that must never stop the step: getMessaging() itself throws when messaging isn't set up (for example
 * the mock provider in live payment mode), before any .catch could run.
 */
async function quietly(send: () => Promise<unknown>) { try { await send(); } catch { /* best effort */ } }

/** The shared short code's keyword with a space, or nothing (rider-texts.ts smsReplyTo). */
const smsWord = () => { const k = smsReplyTo()?.keyword; return k ? `${k} ` : ''; };

/** A call to someone who isn't the rider: the words are kept first, for when the phone is answered (call-script.ts). */
async function callWithScript(client: any, phone: string, text: string, codeKey: string) {
  const m = getMessaging(); // throws first when messaging isn't set up, so nothing is kept for a call never placed
  if (!callsReady()) throw new Error('MESSAGING_NOT_CONFIGURED');
  await keepCallScript(client, phone, text, codeKey);
  await m.callWithMessage(phone, text);
}

/** What a couldn't-deliver reply starts with when Cleer is calling the buyer, so the chat and page can say so. */
export const RIDER_CALLING_BUYER = 'Recorded. We’re calling the buyer now. If they call you, go again. If not, take it back to the seller.';

/** One call to a buyer the rider can't reach, with the rider's number. Best effort: false if no call was placed. */
async function callBuyer(client: any, s: any, codeKey: string) {
  try {
    const { data: b } = await client.models.User.get({ id: s.buyerId });
    if (!b?.phoneNumber || b.isPhoneVerified === false) return false;
    const rider = String(s.riderPhone ?? '').replace(/^\+234/, '0').split('').join(' ');
    await callWithScript(client, b.phoneNumber, `This is Cleer. Your rider is at your address with your parcel but couldn’t reach you. Call your rider on ${rider} within the hour, or the parcel goes back to the seller.`, codeKey);
    return true;
  } catch { return false; }
}
