import type { LambdaFunctionURLHandler } from 'aws-lambda';
import { parseWhatsAppEvents, verifyWhatsAppSignature, waHash, waThreadId, whatsappChallenge, whatsappSendFundsReply, WHATSAPP_SEND_FUNDS_ACTOR } from '../shared/whatsapp-support';
import { WhatsAppSupportStore } from '../shared/whatsapp-support-store';

export const handler: LambdaFunctionURLHandler = async event => {
  const headers = { 'Content-Type': 'text/plain', 'Cache-Control': 'no-store' };
  const reply = (statusCode: number, body: string) => ({ statusCode, body, headers });
  if (process.env.WHATSAPP_WEBHOOK_ENABLED !== 'true') return reply(503, 'WhatsApp setup is not enabled.');
  if (event.requestContext.http.method === 'GET') {
    const challenge = whatsappChallenge(event.queryStringParameters ?? {}, process.env.WHATSAPP_WEBHOOK_VERIFY_TOKEN);
    return challenge === null ? reply(403, 'Verification failed.') : reply(200, challenge);
  }
  if (event.requestContext.http.method !== 'POST') return reply(405, 'Method not allowed.');
  const raw = Buffer.from(event.body ?? '', event.isBase64Encoded ? 'base64' : 'utf8');
  if (raw.length > 3 * 1024 * 1024) return reply(413, 'Payload too large.');
  const signature = Object.entries(event.headers).find(([k]) => k.toLowerCase() === 'x-hub-signature-256')?.[1];
  if (!verifyWhatsAppSignature(raw, signature, process.env.WHATSAPP_META_APP_SECRET)) return reply(401, 'Invalid signature.');
  let parsed: ReturnType<typeof parseWhatsAppEvents>;
  try { parsed = parseWhatsAppEvents(JSON.parse(raw.toString('utf8')), process.env.WHATSAPP_BUSINESS_ACCOUNT_ID ?? '', process.env.WHATSAPP_PHONE_NUMBER_ID ?? ''); }
  catch { return reply(400, 'Invalid payload or account configuration.'); }
  const store = new WhatsAppSupportStore();
  const tasks = [...parsed.messages.map(m => async () => {
    await store.inbound(m);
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
