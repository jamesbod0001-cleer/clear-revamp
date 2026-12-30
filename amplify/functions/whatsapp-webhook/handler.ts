import type { LambdaFunctionURLHandler } from 'aws-lambda';
import { InvokeCommand, LambdaClient } from '@aws-sdk/client-lambda';
import { parseWhatsAppEvents, verifyWhatsAppSignature, waHash, waThreadId, whatsappChallenge, whatsappSendFundsReply, WHATSAPP_SEND_FUNDS_ACTOR } from '../shared/whatsapp-support';
import { WhatsAppSupportStore } from '../shared/whatsapp-support-store';
import { parseTermiiEvents, termiiSignatureValid, termiiSourceAllowed, termiiWebhookAllowed } from '../shared/termii-whatsapp';
import { whatsappProvider } from '../shared/whatsapp-provider';

const lambda = new LambdaClient({});
/**
 * A message already stored is answered again only as the provider's own retry of a post that failed (its first try
 * stored the message, then the hand-off to the assistant failed). Anything later is a replay and is never acted on.
 */
const RETRY_WINDOW_MS = 15 * 60_000;
export const handler: LambdaFunctionURLHandler = async event => {
  const headers = { 'Content-Type': 'text/plain', 'Cache-Control': 'no-store' };
  const reply = (statusCode: number, body: string) => ({ statusCode, body, headers });
  if (process.env.WHATSAPP_WEBHOOK_ENABLED !== 'true') return reply(503, 'WhatsApp setup is not enabled.');
  const termii = whatsappProvider() === 'termii';
  if (termii) {
    // Optional: only Termii's own addresses (WHATSAPP_TERMII_SOURCE_IPS). Termii doesn't publish them, so this stays
    // unset unless they confirm the list.
    if (!termiiSourceAllowed(event.requestContext.http.sourceIp, process.env.WHATSAPP_TERMII_SOURCE_IPS)) {
      console.warn('Termii webhook refused: source address not allowed');
      return reply(403, 'Not allowed.');
    }
    // Termii has no handshake: every request must carry the private token saved with the URL in Termii's console
    // (the setting may list the new and the previous token while it is being changed).
    if (!termiiWebhookAllowed(event.queryStringParameters?.token, process.env.WHATSAPP_WEBHOOK_VERIFY_TOKEN)) {
      console.warn('Termii webhook refused', { method: event.requestContext.http.method, hasToken: !!event.queryStringParameters?.token,
        queryKeys: Object.keys(event.queryStringParameters ?? {}) });
      return reply(401, 'Invalid token.');
    }
    if (event.requestContext.http.method === 'GET') return reply(200, 'OK');
  }
  if (event.requestContext.http.method === 'GET') {
    const challenge = whatsappChallenge(event.queryStringParameters ?? {}, process.env.WHATSAPP_WEBHOOK_VERIFY_TOKEN);
    return challenge === null ? reply(403, 'Verification failed.') : reply(200, challenge);
  }
  if (event.requestContext.http.method !== 'POST') return reply(405, 'Method not allowed.');
  const raw = Buffer.from(event.body ?? '', event.isBase64Encoded ? 'base64' : 'utf8');
  if (raw.length > 3 * 1024 * 1024) return reply(413, 'Payload too large.');
  const signature = Object.entries(event.headers ?? {}).find(([k]) => k.toLowerCase() === 'x-hub-signature-256')?.[1];
  if (!termii && !verifyWhatsAppSignature(raw, signature, process.env.WHATSAPP_META_APP_SECRET)) return reply(401, 'Invalid signature.');
  // Termii's signed events (X-Termii-Signature), required once its secret key is set (WHATSAPP_TERMII_SIGNING_SECRET).
  if (termii && process.env.WHATSAPP_TERMII_SIGNING_SECRET) {
    const termiiSignature = Object.entries(event.headers ?? {}).find(([k]) => k.toLowerCase() === 'x-termii-signature')?.[1];
    if (!termiiSignatureValid(raw, termiiSignature, process.env.WHATSAPP_TERMII_SIGNING_SECRET)) {
      console.warn('Termii webhook refused: signature', { present: !!termiiSignature });
      return reply(401, 'Invalid signature.');
    }
  }
  let parsed: ReturnType<typeof parseWhatsAppEvents>;
  try {
    const payload = JSON.parse(raw.toString('utf8'));
    const account = process.env.WHATSAPP_BUSINESS_ACCOUNT_ID ?? '', sender = process.env.WHATSAPP_PHONE_NUMBER_ID ?? '';
    parsed = termii ? parseTermiiEvents(payload, account, sender) : parseWhatsAppEvents(payload, account, sender);
  } catch { return reply(400, 'Invalid payload or account configuration.'); }
  if (termii) console.info('Termii webhook', termiiShape(raw, event.headers, process.env.WHATSAPP_PHONE_NUMBER_ID), { kept: parsed.messages.length });
  const store = new WhatsAppSupportStore();
  const tasks = [...parsed.messages.map(m => async () => {
    const seen = await store.inbound(m);
    // Replay protection by message id: a message stored before is never answered twice (see RETRY_WINDOW_MS).
    if (seen?.duplicate && !(Date.now() - Date.parse(String(seen.storedAt ?? '')) < RETRY_WINDOW_MS)) return;
    const assistant = process.env.WHATSAPP_ASSISTANT_ENABLED === 'true' ? process.env.WHATSAPP_ASSISTANT_FUNCTION : undefined;
    if (assistant) {
      // The assistant answers separately, so a slow reply never delays this acknowledgement or causes a Termii retry.
      await lambda.send(new InvokeCommand({ FunctionName: assistant, InvocationType: 'Event', Payload: Buffer.from(JSON.stringify({
        messageId: m.id, threadId: waThreadId(m.accountId, m.phoneId, m.address), number: m.address, name: m.name, text: m.text, choiceId: m.choiceId, audio: m.audio, photo: m.photo,
      })) }));
      return;
    }
    const text = whatsappSendFundsReply(m.text);
    if (!text || Date.now() - Date.parse(m.at) >= 86_400_000 - 30_000) return;
    try {
      await store.reply({
        threadId: waThreadId(m.accountId, m.phoneId, m.address),
        requestId: waHash(`send-funds:${m.id}`).slice(0, 32),
        actor: WHATSAPP_SEND_FUNDS_ACTOR, name: 'Cleer', text, resolve: false,
      });
    } catch {
      // Inbound is already durable. An ambiguous reply stays in the inbox for review.
      console.warn('WhatsApp Send Funds handoff was not confirmed.');
    }
  }), ...parsed.statuses.map(s => () => store.delivery(s))];
  let next = 0, failed = false;
  // Bounded concurrency handles batches without dropping later events on a failed item.
  await Promise.all(Array.from({ length: Math.min(8, tasks.length) }, async () => {
    while (next < tasks.length) {
      const i = next++;
      try { await tasks[i](); } catch { failed = true; }
    }
  }));
  if (failed) {
    console.error('WhatsApp persistence failed; webhook retry required.'); // No payload/phone/text/secrets.
    return reply(503, 'Retry required.');
  }
  return reply(200, 'OK');
};

/** Only the shape of a Termii event, so a payload Cleer does not understand can be fixed. No text, numbers or names. */
function termiiShape(raw: Buffer, headers: Record<string, string | undefined>, device: string | undefined) {
  let body: any;
  try { body = JSON.parse(raw.toString('utf8')); } catch { return { json: false, contentType: headers['content-type'] }; }
  const e = Array.isArray(body) ? body[0] : body;
  const word = (v: unknown) => typeof v === 'string' ? v.replace(/[^A-Za-z_ -]/g, '').slice(0, 30) : typeof v;
  return { array: Array.isArray(body), keys: Object.keys(e ?? {}).slice(0, 30), type: word(e?.type), channel: word(e?.channel),
    status: word(e?.status), receiverIsDevice: e?.receiver === device, receiverKind: word(typeof e?.receiver === 'string' && /^\d+$/.test(e.receiver) ? 'digits' : typeof e?.receiver),
    senderDigits: String(e?.waId ?? e?.from ?? e?.sender ?? '').replace(/\D/g, '').length, messageType: word(e?.messageType),
    messageKind: typeof e?.message, messageKeys: e?.message && typeof e.message === 'object' ? Object.keys(e.message).slice(0, 20) : [], idKind: typeof (e?.messageId ?? e?.message_id), receivedAt: typeof (e?.receivedAt ?? e?.received_at),
    contentType: headers['content-type'], choicePaths: choicePaths(e) };
}
/** Where a button or list choice sits: paths to values that look like Cleer's own option ids, and object shapes. */
function choicePaths(value: unknown, path = '', out: string[] = []): string[] {
  if (out.length > 20 || path.split('.').length > 5) return out;
  if (typeof value === 'string' && /^(?:t|wa)_[a-z0-9_]{2,40}$/.test(value)) out.push(`${path}=${value}`);
  else if (value && typeof value === 'object') {
    if (path) out.push(`${path}{${Object.keys(value).slice(0, 12).join(',')}}`);
    for (const [k, v] of Object.entries(value)) choicePaths(v, path ? `${path}.${k}` : k, out);
  }
  return out;
}
