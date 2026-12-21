import { publicWebBase } from './public-web-base';
import { createHash, createHmac, timingSafeEqual } from 'node:crypto';

export const waHash = (s: string) => createHash('sha256').update(s).digest('hex');
export const waThreadId = (account: string, number: string, sender: string) => `wa_${waHash(`${account}:${number}:${sender}`)}`;
export const waReplyId = (thread: string, request: string) => `waout_${waHash(`${thread}:${request}`)}`;
const equal = (a: string, b: string) => { const x = Buffer.from(a), y = Buffer.from(b); return x.length === y.length && timingSafeEqual(x, y); };
export function verifyWhatsAppSignature(raw: Buffer, signature: string | undefined, secret: string | undefined) {
  return !!secret && secret.length >= 16 && /^sha256=[a-f0-9]{64}$/.test(signature ?? '') &&
    equal(signature!, `sha256=${createHmac('sha256', secret).update(raw).digest('hex')}`);
}
export function whatsappChallenge(query: Record<string, string | undefined>, token: string | undefined) {
  if (!token || token.length < 32 || query['hub.mode'] !== 'subscribe' ||
      !equal(query['hub.verify_token'] ?? '', token) || !/^\d{1,100}$/.test(query['hub.challenge'] ?? '')) return null;
  return query['hub.challenge']!;
}
/** A voice note's reference (Svc-9): Meta's media id, or the file link Termii gives. Never fetched here. */
export type WhatsAppAudio = { provider: 'meta'; mediaId: string; mime?: string } | { provider: 'termii'; url: string; mime?: string };
/** A photo's reference and caption (a seller adding a shop item, wa-bot/photo-listing.ts). Never fetched here. */
export type WhatsAppPhoto = { provider: 'meta'; mediaId: string; mime?: string; caption?: string } | { provider: 'termii'; url: string; mime?: string; caption?: string };
export interface WhatsAppInbound { id: string; accountId: string; phoneId: string; address: string; name: string; text: string; at: string; choiceId?: string; audio?: WhatsAppAudio; photo?: WhatsAppPhoto }
const imageMime = (v: unknown) => typeof v === 'string' && /^image\/(jpeg|png|webp)$/i.test(v) ? v.toLowerCase() : undefined;
const captionOf = (v: unknown) => typeof v === 'string' && v.trim() ? v.replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, 300) : undefined;
const mimeOf = (v: unknown) => typeof v === 'string' && /^audio\/[a-z0-9.+-]{1,40}(?:;\s*codecs=[a-z0-9.-]{1,20})?$/i.test(v) ? v.toLowerCase() : undefined;
export interface WhatsAppStatus { id: string; providerId: string; phoneId: string; address: string; status: 'SENT' | 'DELIVERED' | 'READ' | 'FAILED'; at: string }
function timestamp(value: unknown, now: number) {
  const n = typeof value === 'string' && /^\d{1,12}$/.test(value) ? Number(value) * 1000 : NaN;
  return Number.isFinite(n) && n > now - 90 * 86400000 && n <= now + 60000 ? new Date(n).toISOString() : null;
}
const address = (phone: unknown, user: unknown) => typeof phone === 'string' && /^[1-9]\d{7,14}$/.test(phone) ? `+${phone}` :
  typeof user === 'string' && /^US\.(?:ENT\.)?\d{1,40}$/.test(user) ? user : null;

/** Only selected account/phone data is consumed. Media is represented (a voice note by its id), never downloaded here. */
export function parseWhatsAppEvents(payload: any, account: string, number: string, now = Date.now()) {
  const messages: WhatsAppInbound[] = [], statuses: WhatsAppStatus[] = [];
  if (!/^\d+$/.test(account) || !/^\d+$/.test(number)) throw new Error('WHATSAPP_NOT_READY');
  if (payload?.object !== 'whatsapp_business_account') return { messages, statuses };
  for (const entry of Array.isArray(payload.entry) ? payload.entry : []) {
    if (!entry || entry.id !== account) continue;
    for (const change of Array.isArray(entry.changes) ? entry.changes : []) {
      if (!change) continue;
      const v = change.value;
      if (change.field !== 'messages' || v?.messaging_product !== 'whatsapp' || v?.metadata?.phone_number_id !== number) continue;
      for (const m of Array.isArray(v.messages) ? v.messages : []) {
        if (!m) continue;
        const from = address(m.from, m.from_user_id), at = timestamp(m.timestamp, now);
        if (!from || !at || typeof m.id !== 'string' || !m.id.startsWith('wamid.') || m.id.length > 1024) continue;
        const contact = (Array.isArray(v.contacts) ? v.contacts : []).find((c: any) => address(c?.wa_id, c?.user_id) === from);
        const name = typeof contact?.profile?.name === 'string' ? contact.profile.name.slice(0, 100) : 'WhatsApp customer';
        const body = m.type === 'text' ? m.text?.body : m.type === 'button' ? m.button?.text :
          m.type === 'interactive' ? m.interactive?.button_reply?.title ?? m.interactive?.list_reply?.title : null;
        // Delivery receipts/reactions must not extend the service window.
        if (m.type === 'reaction' || m.type === 'system') continue;
        const text = typeof body === 'string' && body.trim() ? body.slice(0, 4096) :
          `[${String(m.type ?? 'unsupported').replace(/[^a-z_]/g, '').slice(0, 30)} message received. Ask the customer to describe it in text; attachments are not imported.]`;
        // A voice note or audio file keeps its media id, so the assistant can listen to it (Svc-9). Staff still see the line above.
        const audio = m.type === 'audio' && typeof m.audio?.id === 'string' && /^\d{1,40}$/.test(m.audio.id)
          ? { audio: { provider: 'meta' as const, mediaId: m.audio.id, mime: mimeOf(m.audio.mime_type) } } : {};
        const photo = m.type === 'image' && typeof m.image?.id === 'string' && /^\d{1,40}$/.test(m.image.id)
          ? { photo: { provider: 'meta' as const, mediaId: m.image.id, mime: imageMime(m.image.mime_type), caption: captionOf(m.image.caption) } } : {};
        messages.push({ id: m.id, accountId: account, phoneId: number, address: from, name, text, at, ...audio, ...photo });
      }
      for (const s of Array.isArray(v.statuses) ? v.statuses : []) {
        if (!s) continue;
        const to = address(s.recipient_id, s.recipient_user_id), at = timestamp(s.timestamp, now);
        if (!to || !at || !/^waout_[a-f0-9]{64}$/.test(s.biz_opaque_callback_data ?? '') ||
            typeof s.id !== 'string' || !s.id.startsWith('wamid.') || !['sent', 'delivered', 'read', 'failed'].includes(s.status)) continue;
        statuses.push({ id: s.biz_opaque_callback_data, providerId: s.id, phoneId: number,
          address: to, status: s.status.toUpperCase(), at } as WhatsAppStatus);
      }
    }
  }
  return { messages, statuses };
}
export function requireWhatsAppReply(thread: any, now = Date.now(), source: Record<string, string | undefined> = process.env) {
  if (source.WHATSAPP_SUPPORT_ENABLED !== 'true') throw new Error('WhatsApp replies are not enabled yet.');
  if (!thread || thread.channel !== 'WHATSAPP' || thread.channelPhoneNumberId !== source.WHATSAPP_PHONE_NUMBER_ID ||
      thread.channelAccountId !== source.WHATSAPP_BUSINESS_ACCOUNT_ID) throw new Error('WhatsApp conversation does not match the configured account.');
  const at = Date.parse(thread.lastInboundAt ?? '');
  // Leave 30s for the provider call rather than starting exactly on the 24-hour boundary.
  if (!Number.isFinite(at) || at > now + 60000 || now >= at + 86400000 - 30000) {
    throw new Error('The WhatsApp reply window has closed. Wait for a new customer message; an OTP template cannot be used for support.');
  }
}

export const WHATSAPP_SEND_FUNDS_ACTOR = 'system:whatsapp-send-funds';

export function whatsappSendFundsReply(text: string, source: Record<string, string | undefined> = process.env) {
  if (source.WHATSAPP_SEND_FUNDS_ENABLED !== 'true' || !/^send funds$/i.test(text.trim())) return null;
  const allowed = publicWebBase(source);
  if (!allowed) return null;
  const url = new URL('/login', allowed);
  url.searchParams.set('redirect-to', '/agreements/create_agreement/send');
  return `Open Cleer to create and review your agreement. Sign in to continue. ${url.href}`;
}
export const whatsappDeliveryRank: Record<string, number> = { PENDING: 0, UNKNOWN: 0, ACCEPTED: 1, SENT: 2, FAILED: 3, DELIVERED: 4, READ: 5 };
