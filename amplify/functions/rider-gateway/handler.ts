import { moveRiderShipment } from '../shared/rider-state';
import type { LambdaFunctionURLHandler } from 'aws-lambda';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/rider-gateway';
import type { Schema } from '../../data/resource';
import { getMessaging } from '../shared/providers/messaging-provider';
import { appendDeliveryEvent } from '../shared/proof-chain';
import { checkHandoverCode } from '../shared/handover-code';
import { handoverCodeMatches } from '../shared/proof-chain';
import { createActivityRecord } from '../shared/activity.utils';
import { startInspection } from '../shared/inspection';
import { holdRelease } from '../shared/dispute-holds';
import { riderWebAction, riderWebPage, riderMessage, buyerForRider, type RiderPayeeDeps } from '../shared/rider-web';
import { riderText } from '../shared/rider-texts';
import { bookFundedRiderShipment, riderFeeFunded } from '../shared/rider-payments';
import { getIdentityProvider } from '../shared/providers/identity-provider';
import { getBaseUrl, resolveAccountName, tokenFromProcessEnv } from '../shared/flutterwave.client';
import { S3Client, PutObjectCommand } from '@aws-sdk/client-s3';

const logger = new Logger({ serviceName: 'rider-gateway' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const s3 = new S3Client({});

let bankCache: { at: number; banks: { code: string; name: string }[] } | null = null;
const payee: RiderPayeeDeps = {
  async storeSelfie(key, jpeg) {
    await s3.send(new PutObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key, Body: jpeg, ContentType: 'image/jpeg', ServerSideEncryption: 'AES256' }));
  },
  verify: async (idType, id, selfie) => {
    const provider = await getIdentityProvider();
    return idType === 'BVN' ? provider.verifyBvnWithSelfie(id, selfie) : provider.verifyNinWithSelfie(id, selfie);
  },
  bankName: async (number, bankCode) => resolveAccountName(number, bankCode, await tokenFromProcessEnv(), process.env.AMPLIFY_DATA_BUSINESS_ENV!),
  async banks() {
    if (bankCache && Date.now() - bankCache.at < 6 * 3600000) return bankCache.banks;
    const r = await fetch(`${getBaseUrl(process.env.AMPLIFY_DATA_BUSINESS_ENV!)}/banks?country=NG`, { headers: { Authorization: `Bearer ${await tokenFromProcessEnv()}` } });
    const body: any = await r.json().catch(() => null);
    if (!r.ok || !Array.isArray(body?.data)) throw new Error('BANKS_UNAVAILABLE|Bank list is unavailable. Try again shortly.');
    const banks = body.data.filter((b: any) => b?.code && b?.name).map((b: any) => ({ code: String(b.code), name: String(b.name) })).sort((a: any, b: any) => a.name.localeCompare(b.name));
    bankCache = { at: Date.now(), banks };
    return banks;
  },
  get pepper() { return process.env.NIN_PEPPER ?? ''; },
};

/**
 * Riders without data. One function URL handles USSD sessions, SMS replies and voice DTMF.
 * The rider's phone must match the phone the seller assigned. Delivery needs the buyer's 6-digit code.
 *
 *  USSD:  1 Picked up · 2 On the way · 3 Delivered (enter code) · 4 Problem
 *  SMS:   PICKUP ABC123 | DELIVERED ABC123 482913 | PROBLEM ABC123 buyer not answering
 *  Voice: press 1/2/3 (3 then code digits)
 */
export const handler: LambdaFunctionURLHandler = async (event) => {
  if (event.requestContext.http.method === 'GET') return riderWebPage();
  if ((event.headers['content-type'] ?? '').includes('application/json')) {
    let body: any;
    try { body = JSON.parse(event.body ?? '{}'); } catch { return { statusCode: 400, body: JSON.stringify({ message: 'Invalid request.' }) }; }
    if (body.riderToken) {
      try { return { statusCode: 200, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }, body: JSON.stringify(await riderWebAction(client, body, apply, payee, env.HANDOVER_CODE_KEY)) }; }
      catch (e: any) { logger.warn('rider web action refused', { action: body.action, code: String(e?.message ?? '').split('|')[0] }); return { statusCode: 400, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }, body: JSON.stringify({ message: riderMessage(e) }) }; }
    }
  }
  const m = getMessaging();
  const raw = event.isBase64Encoded ? Buffer.from(event.body ?? '', 'base64').toString() : (event.body ?? '');
  if (!m.verifyInbound(event.headers as any, raw, event.queryStringParameters as any)) return { statusCode: 401, body: 'unauthorised' };
  const msg = m.parseInbound(event.headers['content-type'] ?? '', raw);

  const { data: found } = await client.models.Shipment.shipmentsByRiderPhone({ riderPhone: msg.phone });
  // A fee paid since the last update unlocks pickup for basic-phone riders too.
  const mine = await Promise.all(found.map(s => s.method === 'RIDER' && s.status === 'CREATED' ? bookFundedRiderShipment(client, s).catch(() => s) : s));
  const active = mine.filter(s => s.method === 'RIDER' && ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY', 'RETURNING'].includes(s.status!));
  const src = msg.channel === 'USSD' ? 'RIDER_USSD' : msg.channel === 'SMS' ? 'RIDER_SMS' : 'RIDER_VOICE';

  if (msg.channel === 'USSD') {
    const parts = msg.text ? msg.text.split('*') : [];
    if (!active.length) return m.ussdReply('No active Cleer delivery for this number.', true);
    const s = active.length === 1 ? active[0] : null;
    if (parts.length === 0) {
      // Several jobs: pick one by its number in the list, not by typing a 6-character reference.
      return m.ussdReply(s ? ussdMenu(s) : `Choose a delivery:\n${active.map((a, i) => `${i + 1}. ${a.riderRef}`).join('\n')}`, false);
    }
    const [first, ...rest] = s ? parts : parts.slice(1);
    const target = s ?? active[Number(parts[0]) - 1] ?? active.find(a => a.riderRef === parts[0].toUpperCase());
    if (!target) return m.ussdReply('Delivery not found.', true);
    if (first === undefined) return m.ussdReply(ussdMenu(target), false);
    if (first === '6' && !rest[0]) return m.ussdReply('Why?\n1. Buyer not picking up\n2. Buyer refused\n3. Wrong address\n4. Problem with item', false);
    if (first === '6') return m.ussdReply(await apply(target, '6', ({ '1': 'UNREACHABLE', '2': 'REFUSED', '3': 'WRONG_ADDRESS', '4': 'ITEM_PROBLEM' } as any)[rest[0]] ?? '', src), true);
    if (first === '1' && !rest[0] && target.pickupCodeHash && target.status === 'BOOKED') return m.ussdReply('Enter the seller’s 4-digit pickup code:', false);
    if (first === '3' && !rest[0]) return m.ussdReply('Enter the buyer’s 6-digit code:', false);
    if (first === '4' && !rest[0]) return m.ussdReply('1. Buyer not answering\n2. Wrong address\n3. Item damaged\n4. Other', false);
    const res = await apply(target, first, rest[0], src);
    return m.ussdReply(res, true);
  }

  if (msg.channel === 'VOICE') {
    const target = active[0];
    const selfUrl = `https://${event.requestContext.domainName}${event.rawPath}?${event.rawQueryString}`;
    if (!target) return m.voiceSay ? m.voiceSay('There is no active Cleer delivery for this number. Goodbye.') : { statusCode: 200, body: '' };
    if (!msg.text) {
      const pickedUp = target.pickupCodeHash && target.status === 'BOOKED' ? "Press 1 then the seller's four digit pickup code then hash if you have picked up the item." : 'Press 1 if you have picked up the item.';
      const prompt = `Cleer delivery ${(target.riderRef ?? '').split('').join(' ')}. ${pickedUp} Press 2 if you are on the way. Press 3 then the buyer's six digit code then hash if delivered. Press 4 to report a problem.`;
      return m.voiceMenu ? m.voiceMenu(prompt, selfUrl) : { statusCode: 200, body: '' };
    }
    const res = await apply(target, msg.text[0], msg.text.slice(1).replace('#', ''), src);
    return m.voiceSay ? m.voiceSay(res) : { statusCode: 200, body: res };
  }

  // SMS
  const t = msg.text.trim().toUpperCase().split(/\s+/);
  let target, op, arg;
  {
    const cmd = { PICKUP: '1', ONWAY: '2', DELIVERED: '3', PROBLEM: '4', GATE: '5', FAILED: '6', AGAIN: '7' }[t[0] as string];
    target = active.find(a => a.riderRef === t[1]) ?? (!t[1] && active.length === 1 ? active[0] : undefined);
    op = cmd; arg = t.slice(2).join(' ');
  }
  const reply = !target ? 'Cleer: no matching delivery. Check the ref in your SMS.' : !op ? `Cleer: reply PICKUP ${target.riderRef} then the seller's code, GATE ${target.riderRef} at the buyer's gate, DELIVERED ${target.riderRef} then the buyer's code, or PROBLEM ${target.riderRef} and what happened.` : await apply(target, op, arg, src);
  if (msg.channel === 'SMS') await m.sendSms(msg.phone, reply);
  return { statusCode: 200, body: reply };
};

async function apply(s: any, op: string, arg: string | undefined, source: string): Promise<string> {
  const { data: latest } = await client.models.Shipment.get({ id: s.id });
  const { data: agreement } = await client.models.Agreement.get({ id: s.agreementId });
  if (!latest || latest.riderPhone !== s.riderPhone || !agreement || agreement.activeShipmentId !== s.id || !['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(agreement.status!)) return 'Delivery updates are paused or closed. Refresh for the current status.';
  s = latest;
  if (s.riderFeeAgreementId && !await riderFeeFunded(client, s)) return 'Your fee is not secured held safely yet. Do not pick up until it is paid.';
  if (op === '1' && s.status !== 'BOOKED') return 'Pickup is already recorded or this delivery has moved on.';
  if (['2', '3', '5', '6'].includes(op) && !['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'].includes(s.status)) return 'Record pickup first, or refresh for the current delivery status.';
  if (op === '7' && s.status !== 'RETURNING') return 'This delivery is not on its way back.';
  if (op === '2' && s.status === 'OUT_FOR_DELIVERY') return 'Status: already on the way.';
  const actor = `RIDER:${s.riderPhone}`;
  switch (op) {
    case '1':
      // The seller's pickup code proves the rider is collecting this parcel. SMS: PICKUP <ref> <code>.
      if (s.pickupCodeHash && !(arg ?? '').trim()) return `Pickup needs the seller’s 4-digit code. Ask the seller for it${source === 'RIDER_SMS' ? `, then reply PICKUP ${s.riderRef} and the code` : ' and try again'}.`;
      if (s.pickupCodeHash && !handoverCodeMatches(arg ?? '', s.pickupCodeHash, env.HANDOVER_CODE_KEY)) return 'That pickup code doesn’t match. Ask the seller for the code.';
      await moveRiderShipment(client, s, 'PICKED_UP');
      await appendDeliveryEvent(client, s, { type: 'PICKED_UP', source, actorId: actor });
      await createActivityRecord(client, s.buyerId, 'DELIVERY', 'Rider picked up your item', `${s.riderName ?? 'The rider'} is on the way.`, s.agreementId);
      // A rider without the page (basic phone, or working by SMS, USSD or a call) is texted where to deliver.
      if (source !== 'RIDER_WEB' || (s.riderPhoneType && s.riderPhoneType !== 'SMART')) {
        const to = await buyerForRider(client, agreement, s, env.HANDOVER_CODE_KEY).catch(() => null);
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
      const result = await checkHandoverCode(client, s, arg ?? '', env.HANDOVER_CODE_KEY);
      if (result === 'EXPIRED') return 'The delivery code expired. Ask the buyer to get a new one in Cleer.';
      if (result === 'LOCKED') return 'Too many wrong codes. Try again in 30 minutes.';
      if (result === 'WRONG') {
        await appendDeliveryEvent(client, s, { type: 'ISSUE', source, actorId: actor, note: 'Wrong delivery code (rider)' });
        return 'That code doesn’t match. Ask the receiver to check their Cleer app.';
      }
      const now = new Date().toISOString();
      await moveRiderShipment(client, s, 'DELIVERED', { deliveredAt: now });
      await appendDeliveryEvent(client, s, { type: 'CODE_CONFIRMED', source, actorId: actor });
      const { data: ag } = await client.models.Agreement.get({ id: s.agreementId });
      if (ag) await startInspection(client, ag, actor, { deliveryMethod: s.method }); // v6 shared rules
      return 'Delivered. Code confirmed.';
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
      await appendDeliveryEvent(client, s, { type: 'AT_DOOR', source, actorId: actor });
      await createActivityRecord(client, s.buyerId, 'DELIVERY', 'Your rider is at the gate', `${s.riderName ?? 'Your rider'} is outside. Check the item before you give your code.`, s.agreementId);
      const { data: b } = await client.models.User.get({ id: s.buyerId });
      if (b?.phoneNumber && b.isPhoneVerified !== false) await getMessaging().sendSms(b.phoneNumber, `Cleer: your rider ${s.riderName ?? ''} is at your gate with your parcel. Check it before you give your code.`.replace('  ', ' ')).catch(() => undefined);
      return 'The buyer has been told you are at the gate.';
    }
    case '6': {
      // Couldn't deliver. The money stays held, the buyer gets an hour to call the rider, then the parcel goes back.
      const reason = ({ UNREACHABLE: 'Buyer not picking up', REFUSED: 'Buyer refused the item', WRONG_ADDRESS: 'Wrong address', ITEM_PROBLEM: 'Problem with the item' } as any)[(arg ?? '').toUpperCase()] ?? 'Could not deliver';
      await moveRiderShipment(client, s, 'RETURNING', { issueOpenAt: new Date().toISOString() });
      await appendDeliveryEvent(client, s, { type: 'NOT_DELIVERED', source, actorId: actor, note: reason });
      const { data: ag } = await client.models.Agreement.get({ id: s.agreementId });
      if (ag) await holdRelease(client, ag, 'DELIVERY_FAILED', actor).catch(() => undefined);
      await createActivityRecord(client, s.buyerId, 'DELIVERY', 'The rider couldn’t deliver', `${reason}. Call ${s.riderName ?? 'the rider'} on ${s.riderPhone} within the hour, or the parcel goes back to the seller. Your money stays held.`, s.agreementId);
      await createActivityRecord(client, s.sellerId, 'DELIVERY', 'The rider couldn’t deliver', `${reason}. If the buyer doesn’t call within the hour, the rider brings it back to you. Tap “Item is back with me” when you have it.`, s.agreementId);
      await client.models.ExceptionCase.create({ kind: 'RETURN_REVIEW', severity: 'MEDIUM', status: 'OPEN', agreementId: s.agreementId, userId: s.sellerId, summary: `Rider couldn’t deliver: ${reason}`,
        suggestedAction: 'Find out who caused it. Buyer unreachable, wrong address or refused without cause: the buyer pays the trip back (use a split so the seller is repaid from the buyer’s refund). Item wrong or damaged: the seller pays it. Then arrange a new delivery or cancel. Cleer pays nothing.', createdAt: new Date().toISOString() } as any).catch(() => undefined);
      return `Recorded. Wait up to an hour for the buyer to call you, then take it back to the seller.`;
    }
    case '7':
      // The buyer called back: the rider goes again.
      await moveRiderShipment(client, s, 'OUT_FOR_DELIVERY');
      await appendDeliveryEvent(client, s, { type: 'OUT_FOR_DELIVERY', source, actorId: actor, note: 'Going again after the buyer called' });
      await createActivityRecord(client, s.buyerId, 'DELIVERY', 'Your rider is coming again', `${s.riderName ?? 'Your rider'} is bringing your item again.`, s.agreementId);
      return 'Back on the way to the buyer.';
    default: logger.info('unknown op', { op }); return 'Unknown option.';
  }
}

/** The USSD menu for one delivery: what the rider can do at this step. */
function ussdMenu(s: any) {
  if (s.status === 'RETURNING') return `Cleer ${s.riderRef}\n7. Buyer called, going again\n4. Problem`;
  if (s.status === 'BOOKED') return `Cleer ${s.riderRef}\n1. Picked up\n4. Problem`;
  return `Cleer ${s.riderRef}\n2. On the way\n5. At the gate\n3. Delivered\n6. Couldn't deliver\n4. Problem`;
}
