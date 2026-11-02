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
import { createActivityRecord } from '../shared/activity.utils';
import { startInspection } from '../shared/inspection';
import { riderWebAction, riderWebPage } from '../shared/rider-web';

const logger = new Logger({ serviceName: 'rider-gateway' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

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
      try { return { statusCode: 200, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }, body: JSON.stringify(await riderWebAction(client, body, apply)) }; }
      catch (e: any) { return { statusCode: 400, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }, body: JSON.stringify({ message: String(e.message).split('|').at(-1) }) }; }
    }
  }
  const m = getMessaging();
  const raw = event.isBase64Encoded ? Buffer.from(event.body ?? '', 'base64').toString() : (event.body ?? '');
  if (!m.verifyInbound(event.headers as any, raw, event.queryStringParameters as any)) return { statusCode: 401, body: 'unauthorised' };
  const msg = m.parseInbound(event.headers['content-type'] ?? '', raw);

  const { data: mine } = await client.models.Shipment.shipmentsByRiderPhone({ riderPhone: msg.phone });
  const active = mine.filter(s => s.method === 'RIDER' && ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'].includes(s.status!));
  const src = msg.channel === 'USSD' ? 'RIDER_USSD' : msg.channel === 'SMS' ? 'RIDER_SMS' : 'RIDER_VOICE';

  if (msg.channel === 'USSD') {
    const parts = msg.text ? msg.text.split('*') : [];
    if (!active.length) return m.ussdReply('No active Cleer delivery for this number.', true);
    const s = active.length === 1 ? active[0] : null;
    if (parts.length === 0) {
      return m.ussdReply(s ? `Cleer ${s.riderRef}\n1. Picked up\n2. On the way\n3. Delivered\n4. Problem` : `Enter delivery ref:\n${active.map(a => a.riderRef).join(', ')}`, false);
    }
    const [first, ...rest] = s ? parts : parts.slice(1);
    const target = s ?? active.find(a => a.riderRef === parts[0].toUpperCase());
    if (!target) return m.ussdReply('Ref not found.', true);
    if (first === undefined) return m.ussdReply(`Cleer ${target.riderRef}\n1. Picked up\n2. On the way\n3. Delivered\n4. Problem`, false);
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
      const prompt = `Cleer delivery ${(target.riderRef ?? '').split('').join(' ')}. Press 1 if you have picked up the item. Press 2 if you are on the way. Press 3 then the buyer's six digit code then hash if delivered. Press 4 to report a problem.`;
      return m.voiceMenu ? m.voiceMenu(prompt, selfUrl) : { statusCode: 200, body: '' };
    }
    const res = await apply(target, msg.text[0], msg.text.slice(1).replace('#', ''), src);
    return m.voiceSay ? m.voiceSay(res) : { statusCode: 200, body: res };
  }

  // SMS
  const t = msg.text.trim().toUpperCase().split(/\s+/);
  let target, op, arg;
  {
    const cmd = { PICKUP: '1', ONWAY: '2', DELIVERED: '3', PROBLEM: '4' }[t[0] as string];
    target = active.find(a => a.riderRef === t[1]) ?? (active.length === 1 ? active[0] : undefined);
    op = cmd; arg = t.slice(2).join(' ');
  }
  const reply = !target ? 'Cleer: no matching delivery. Check the ref in your SMS.' : !op ? 'Cleer: reply PICKUP <ref>, DELIVERED <ref> <code> or PROBLEM <ref> <note>' : await apply(target, op, arg, src);
  if (msg.channel === 'SMS') await m.sendSms(msg.phone, reply);
  return { statusCode: 200, body: reply };
};

async function apply(s: any, op: string, arg: string | undefined, source: string): Promise<string> {
  const { data: latest } = await client.models.Shipment.get({ id: s.id });
  const { data: agreement } = await client.models.Agreement.get({ id: s.agreementId });
  if (!latest || latest.riderPhone !== s.riderPhone || !agreement || agreement.activeShipmentId !== s.id || !['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(agreement.status!)) return 'Delivery updates are paused or closed. Refresh for the current status.';
  s = latest;
  if (op === '1' && s.status !== 'BOOKED') return 'Pickup is already recorded or this delivery has moved on.';
  if (['2', '3'].includes(op) && !['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'].includes(s.status)) return 'Record pickup first, or refresh for the current delivery status.';
  if (op === '2' && s.status === 'OUT_FOR_DELIVERY') return 'Status: already on the way.';
  const actor = `RIDER:${s.riderPhone}`;
  switch (op) {
    case '1':
      await moveRiderShipment(client, s, 'PICKED_UP');
      await appendDeliveryEvent(client, s, { type: 'PICKED_UP', source, actorId: actor });
      await createActivityRecord(client, s.buyerId, 'DELIVERY', 'Rider picked up your item', `${s.riderName ?? 'The rider'} is on the way.`, s.agreementId);
      return 'Pickup recorded. Thank you.';
    case '2':
      await moveRiderShipment(client, s, 'OUT_FOR_DELIVERY');
      await appendDeliveryEvent(client, s, { type: 'OUT_FOR_DELIVERY', source, actorId: actor });
      return 'Status: on the way.';
    case '3': {
      const result = await checkHandoverCode(client, s, arg ?? '', env.HANDOVER_CODE_KEY);
      if (result === 'LOCKED') return 'Too many wrong codes. The seller has been notified.';
      if (result === 'WRONG') {
        await appendDeliveryEvent(client, s, { type: 'ISSUE', source, actorId: actor, note: 'Wrong handover code (rider)' });
        return 'Wrong code. Ask the buyer to check their Cleer SMS.';
      }
      const now = new Date().toISOString();
      await moveRiderShipment(client, s, 'DELIVERED', { deliveredAt: now });
      await appendDeliveryEvent(client, s, { type: 'CODE_CONFIRMED', source, actorId: actor });
      const { data: ag } = await client.models.Agreement.get({ id: s.agreementId });
      if (ag) await startInspection(client, ag, actor, { deliveryMethod: s.method }); // v6 shared rules
      return 'Delivered. Code confirmed.';
    }
    case '4': {
      const note = ({ '1': 'Buyer not answering', '2': 'Wrong address', '3': 'Item damaged' } as any)[arg ?? ''] ?? arg ?? 'Problem reported';
      await appendDeliveryEvent(client, s, { type: 'ISSUE', source, actorId: actor, note });
      await createActivityRecord(client, s.sellerId, 'DELIVERY', 'Rider reported a problem', note, s.agreementId);
      return 'Problem recorded. The seller will contact you.';
    }
    default: logger.info('unknown op', { op }); return 'Unknown option.';
  }
}
