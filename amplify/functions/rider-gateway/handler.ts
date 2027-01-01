import { riderText, smsReplyTo } from '../shared/rider-texts';
import type { LambdaFunctionURLHandler } from 'aws-lambda';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/rider-gateway';
import type { Schema } from '../../data/resource';
import { getMessaging } from '../shared/providers/messaging-provider';
import { riderWebAction, riderWebPage, riderMessage, type RiderPayeeDeps } from '../shared/rider-web';
import { applyRiderOp } from '../shared/rider-ops';
import { riderChatOp, type RiderChatRequest } from '../shared/rider-chat-ops';
import { bookFundedRiderShipment } from '../shared/rider-payments';
import { moveOpen } from '../shared/rider-new-address';
import { takeCallScript } from '../shared/call-script';
import { takeDealCall } from '../shared/deal-call';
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
    const unavailable = () => new Error('BANKS_UNAVAILABLE|Bank list is unavailable. Try again shortly.');
    let r: Response, body: any;
    try {
      r = await fetch(`${getBaseUrl(process.env.AMPLIFY_DATA_BUSINESS_ENV!)}/banks?country=NG`, { headers: { Authorization: `Bearer ${await tokenFromProcessEnv()}` }, signal: AbortSignal.timeout(8_000) });
      body = await r.json().catch(() => null);
    } catch { throw unavailable(); } // no answer in time, or no connection: the same clear message
    if (!r.ok || !Array.isArray(body?.data)) throw unavailable();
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
 *  USSD:  1 Picked up · 2 On the way · 3 Delivered (enter code) · 4 Problem · 5 At the gate · 6 Couldn't deliver · 7 Go again · 8 Back with the seller
 *  SMS:   PICKUP ABC123 | DELIVERED ABC123 482913 | PROBLEM ABC123 buyer not answering
 *  Voice: press 1/2/3 (3 then code digits)
 */
export const handler: LambdaFunctionURLHandler = async (event) => {
  // The WhatsApp assistant invokes this function directly (no URL, so no requestContext) for riders who work in chat.
  const chat = (event as any).riderChat as RiderChatRequest | undefined;
  if (!event.requestContext && chat) {
    if (process.env.WHATSAPP_RIDER_CHAT_ENABLED !== 'true') return { ok: false, message: 'Not available.' } as any;
    return riderChatOp(client, chat, apply, env.HANDOVER_CODE_KEY) as any;
  }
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
      return m.ussdReply(s ? ussdMenu(s, await moveOpen(client, s.id)) : `Choose a delivery:\n${active.map((a, i) => `${i + 1}. ${a.riderRef}`).join('\n')}`, false);
    }
    const [first, ...rest] = s ? parts : parts.slice(1);
    const target = s ?? active[Number(parts[0]) - 1] ?? active.find(a => a.riderRef === parts[0].toUpperCase());
    if (!target) return m.ussdReply('Delivery not found.', true);
    if (first === undefined) return m.ussdReply(ussdMenu(target, await moveOpen(client, target.id)), false);
    if (first === '6' && !rest[0]) return m.ussdReply('Why?\n1. Buyer not picking up\n2. Buyer refused\n3. Wrong address\n4. Problem with item', false);
    if (first === '6') return m.ussdReply(await apply(target, '6', ({ '1': 'UNREACHABLE', '2': 'REFUSED', '3': 'WRONG_ADDRESS', '4': 'ITEM_PROBLEM' } as any)[rest[0]] ?? '', src), true);
    if (first === '1' && !rest[0] && target.pickupCodeHash && target.status === 'BOOKED') return m.ussdReply('Type the seller’s 4-digit pickup code', false);
    if (first === '3' && !rest[0]) return m.ussdReply('Type the buyer’s 6-digit code', false);
    if (first === '8' && !rest[0]) return m.ussdReply('Type the seller’s 4-digit code', false);
    if (first === '4' && !rest[0]) return m.ussdReply('1. Buyer not answering\n2. Wrong address\n3. Item damaged\n4. Other', false);
    const res = await apply(target, first, rest[0], src);
    return m.ussdReply(res, true);
  }

  if (msg.channel === 'VOICE') {
    // A call between the two people on a deal (deal-call.ts): connect the caller to the other person, once.
    const bridged = !msg.text ? await takeDealCall(client, m, msg.phone, env.HANDOVER_CODE_KEY) : null;
    if (bridged) return bridged;
    // A call Cleer placed to a buyer: say the words kept for it (call-script.ts), once.
    const script = !msg.text ? await takeCallScript(client, msg.phone, env.HANDOVER_CODE_KEY) : null;
    if (script) return m.voiceSay ? m.voiceSay(script) : { statusCode: 200, body: '' };
    const target = active[0];
    const selfUrl = `https://${event.requestContext.domainName}${event.rawPath}?${event.rawQueryString}`;
    if (!target) return m.voiceSay ? m.voiceSay('There is no active Cleer delivery for this number. Goodbye.') : { statusCode: 200, body: '' };
    if (!msg.text) {
      // The same script the rider hears when Cleer calls them, in their language; on the way back, how to finish the return.
      const ref = (target.riderRef ?? '').split('').join(' ');
      const prompt = target.status === 'RETURNING'
        ? `This is Cleer. Delivery ${ref}. Press 7 if the buyer called and you are going again. Press 8 then the seller’s 4-digit code then hash when the parcel is back with the seller.`
        : riderText(target.riderLang, 'voice', { ref: target.riderRef ?? '' }) /* riderText spaces the letters itself */ + (await moveOpen(client, target.id) ? ' The buyer changed the address. Press 9 if you can’t go there, and deliver to the first address.' : '');
      return m.voiceMenu ? m.voiceMenu(prompt, selfUrl) : { statusCode: 200, body: '' };
    }
    const res = await apply(target, msg.text[0], msg.text.slice(1).replace('#', ''), src);
    return m.voiceSay ? m.voiceSay(res) : { statusCode: 200, body: res };
  }

  // SMS
  // On a shared short code every text starts with Cleer's keyword ("CLEER PICKUP AB12CD 4821").
  const sms = smsReplyTo(), kw = sms?.keyword ? `${sms.keyword} ` : '';
  const t = msg.text.trim().toUpperCase().split(/\s+/);
  if (sms?.keyword && t[0] === sms.keyword) t.shift();
  let target, op, arg;
  {
    const cmd = { PICKUP: '1', ONWAY: '2', DELIVERED: '3', PROBLEM: '4', GATE: '5', FAILED: '6', AGAIN: '7', RETURNED: '8', NOADDRESS: '9' }[t[0] as string];
    target = active.find(a => a.riderRef === t[1]) ?? (!t[1] && active.length === 1 ? active[0] : undefined);
    op = cmd; arg = t.slice(2).join(' ');
  }
  const reply = !target ? 'Cleer: no matching delivery. Check the ref in your SMS.' : !op ? `Cleer: text${sms ? ` ${sms.code}` : ''} ${kw}PICKUP ${target.riderRef} then the seller's code, ${kw}GATE ${target.riderRef} at the buyer's gate, ${kw}DELIVERED ${target.riderRef} then the buyer's code, or ${kw}PROBLEM ${target.riderRef} and what happened.` : await apply(target, op, arg, src);
  if (msg.channel === 'SMS') await m.sendSms(msg.phone, reply);
  return { statusCode: 200, body: reply };
};

const apply = (s: any, op: string, arg: string | undefined, source: string) => applyRiderOp(client, s, op, arg, source, env.HANDOVER_CODE_KEY);

/** The USSD menu for one delivery: what the rider can do at this step. */
function ussdMenu(s: any, moved = false) {
  // The buyer changed the address before the first try: the rider can say no (step 9) and deliver to the first one.
  const no = moved ? `\n9. Can’t go to new address` : '';
  if (s.status === 'RETURNING') return `Cleer job ${s.riderRef}\n7. Buyer called, go again\n8. Back with the seller\n4. Problem`;
  if (s.status === 'BOOKED') return `Cleer job ${s.riderRef}\n1. Picked up${no}\n4. Problem`;
  return `Cleer job ${s.riderRef}\n5. At the gate\n3. Delivered\n6. Couldn’t deliver${no}\n2. On the way\n4. Problem`;
}
