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
import { riderWebAction, riderWebPage, type RiderPayeeDeps } from '../shared/rider-web';
import { bookFundedRiderShipment, riderFeeFunded } from '../shared/rider-payments';
import { getIdentityProvider } from '../shared/providers/identity-provider';
import { getBaseUrl, resolveAccountName, tokenFromProcessEnv } from '../shared/flutterwave.client';
import { S3Client, PutObjectCommand } from '@aws-sdk/client-s3';

const logger = new Logger({ serviceName: 'rider-gateway' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const s3 = new S3Client({});

const MESSAGES: Record<string, string> = {
  RIDER_FEE_UNPAID: 'Wait until the requester has paid your fee into escrow before you pick up.',
  RIDER_VERIFICATION_REQUIRED: 'We could not confirm this payout account belongs to you.',
  BANK_NAME_MISMATCH: 'The bank account name does not match your verified name. Use an account in your own name.',
  BANK_ALREADY_LINKED: 'That bank account is linked to another Cleer profile.',
  INVALID_BANK: 'Choose your bank and enter your 10-digit account number.',
  FEE_ACCEPTANCE_REQUIRED: 'Tick the box to accept the fee.',
  PAYEE_LOCKED: 'This fee can no longer be changed.',
  TOO_MANY_ATTEMPTS: 'Too many verification attempts. Ask the requester to contact Cleer support.',
  PAYMENTS_UNAVAILABLE: 'Rider payments are not available right now.',
  LINK_EXPIRED: 'This link has expired. Ask the requester to share a new one.',
  NOT_ACTIVE: 'Updates for this delivery are closed.',
};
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
const riderMessage = (e: any) => { const [code, text] = String(e?.message ?? '').split('|'); return MESSAGES[code] ?? text ?? 'Request failed.'; };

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
      try { return { statusCode: 200, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }, body: JSON.stringify(await riderWebAction(client, body, apply, payee)) }; }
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
    target = active.find(a => a.riderRef === t[1]) ?? (!t[1] && active.length === 1 ? active[0] : undefined);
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
  if (s.riderFeeAgreementId && !await riderFeeFunded(client, s)) return 'Your fee is not secured in escrow yet. Do not pick up until it is paid.';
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
      if (result === 'EXPIRED') return 'The handover code expired. Ask the buyer to get a new one in Cleer.';
      if (result === 'LOCKED') return 'Too many wrong codes. Try again in 30 minutes.';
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
