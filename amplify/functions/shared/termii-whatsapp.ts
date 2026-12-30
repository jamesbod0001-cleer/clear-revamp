import { createHmac, timingSafeEqual } from 'node:crypto';
import type { WhatsAppInbound } from './whatsapp-support';
import { RULES } from './rules';

/** WhatsApp through Termii's device API. The key travels in the body, so it only ever goes to a termii.com host. */
export function termiiWhatsAppConfig(source: Record<string, string | undefined> = process.env) {
  let base: URL;
  try { base = new URL(source.WHATSAPP_TERMII_BASE_URL ?? ''); } catch { throw new Error('WHATSAPP_NOT_READY'); }
  if (base.protocol !== 'https:' || !/^(?:[a-z0-9-]+\.)*termii\.com$/.test(base.hostname) || base.port ||
      base.username || base.password || base.search || base.hash || !/^\/?$/.test(base.pathname)) throw new Error('WHATSAPP_NOT_READY');
  const key = source.WHATSAPP_API_KEY?.trim();
  const device = source.WHATSAPP_PHONE_NUMBER_ID ?? '';
  if (!key || key === 'not-used-in-testing' || /\s/.test(key) || !/^[A-Za-z0-9-]{8,64}$/.test(device)) throw new Error('WHATSAPP_NOT_READY');
  return { base: base.origin, key, device, template: source.WHATSAPP_OTP_TEMPLATE ?? '' };
}

async function post(path: string, body: Record<string, unknown>, request: typeof fetch, timeoutMs: number = RULES.whatsapp.textTimeoutMs) {
  let response: Response;
  try {
    response = await request(path, { method: 'POST', redirect: 'error', signal: AbortSignal.timeout(timeoutMs),
      headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
  } catch { throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED'); }
  return response;
}
async function accepted(response: Response) {
  let result: any;
  try { result = await response.json(); } catch { throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED'); }
  const id = result?.message_id_str ?? result?.message_id;
  if (result?.code !== 'ok' || (typeof id !== 'string' && typeof id !== 'number') || !String(id).trim()) throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED');
  return { messageId: `termii:${String(id).slice(0, 200)}` }; // Accepted by Termii, not proof the phone received it.
}

/** A login code through an approved WhatsApp authentication template set up in Termii. */
export async function sendTermiiWhatsAppOtp(to: string, code: string,
  source: Record<string, string | undefined> = process.env, request: typeof fetch = fetch) {
  if (source.WHATSAPP_OTP_ENABLED !== 'true') throw new Error('WHATSAPP_NOT_READY');
  const c = termiiWhatsAppConfig(source);
  if (!/^[A-Za-z0-9-]{4,64}$/.test(c.template)) throw new Error('WHATSAPP_NOT_READY');
  if (!/^\+[1-9]\d{7,14}$/.test(to) || !/^\d{6}$/.test(code)) throw new Error('WHATSAPP_OTP_INVALID');
  const response = await post(`${c.base}/api/send/template`, {
    api_key: c.key, device_id: c.device, template_id: c.template, phone_number: to.slice(1), data: { otp: code },
  }, request);
  // Do not retry automatically: a timeout can come after Termii accepted the message.
  if (!response.ok) throw new Error(`WHATSAPP_DELIVERY_REJECTED_${response.status}`);
  return accepted(response);
}

/** A free-text support reply. WhatsApp allows these only within 24 hours of the customer's last message. */
export async function sendTermiiWhatsAppSupport(to: string, text: string, _callback: string,
  source: Record<string, string | undefined> = process.env, request: typeof fetch = fetch) {
  if (source.WHATSAPP_SUPPORT_ENABLED !== 'true') throw new Error('WHATSAPP_SUPPORT_NOT_READY');
  const c = termiiWhatsAppConfig(source);
  if (!/^\+[1-9]\d{7,14}$/.test(to) || !text.trim() || text.length > 4096) throw new Error('WHATSAPP_REPLY_INVALID');
  const response = await post(`${c.base}/api/whatsapp/freeform`,
    { api_key: c.key, device_id: c.device, phone_number: to.slice(1), content: text, preview_url: false }, request);
  if (!response.ok) throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED');
  return accepted(response);
}

/**
 * Termii posts to the URL saved in its console, so that URL carries a long random token. `expected` may list more than
 * one token, comma separated (the new one, then the previous one), so the token can be changed in Termii's console
 * without refusing messages in between. Each is at least 32 characters, and every one is compared in constant time.
 */
export function termiiWebhookAllowed(token: string | undefined, expected: string | undefined) {
  if (!token || !expected) return false;
  const given = Buffer.from(token);
  let ok = false;
  for (const candidate of expected.split(',').map(t => t.trim()).filter(t => t.length >= 32)) {
    const want = Buffer.from(candidate);
    // Lengths aren't secret (all tokens are long and random); the bytes are compared without an early exit.
    if (want.length === given.length && timingSafeEqual(want, given)) ok = true;
  }
  return ok;
}

/**
 * Termii's documented event signature: X-Termii-Signature, an HMAC-SHA512 of the request body made with the account's
 * secret key (developers.termii.com/events-and-reports). Read as hex; compared in constant time over the raw bytes.
 */
export function termiiSignatureValid(raw: Buffer, signature: string | undefined, secret: string | undefined) {
  if (!secret || secret.length < 16 || typeof signature !== 'string') return false;
  const given = signature.trim().toLowerCase().replace(/^sha512=/, '');
  if (!/^[a-f0-9]{128}$/.test(given)) return false;
  return timingSafeEqual(Buffer.from(given, 'hex'), createHmac('sha512', secret).update(raw).digest());
}

/**
 * Where Termii's posts may come from, when set: IPv4 addresses or ranges (a.b.c.d or a.b.c.d/n), comma separated.
 * Unset allows any address; anything unreadable in the list allows nothing.
 */
export function termiiSourceAllowed(ip: string | undefined, allowed: string | undefined) {
  const list = (allowed ?? '').split(',').map(x => x.trim()).filter(Boolean);
  if (!list.length) return true;
  const n = ipv4(ip);
  if (n === null) return false;
  return list.some(entry => {
    const [base, bits = '32'] = entry.split('/');
    const b = ipv4(base), size = Number(bits);
    if (b === null || !/^\d{1,2}$/.test(bits) || size > 32) return false;
    const mask = size === 0 ? 0 : (~0 << (32 - size)) >>> 0;
    return ((n & mask) >>> 0) === ((b & mask) >>> 0);
  });
}
function ipv4(ip: string | undefined): number | null {
  const m = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(String(ip ?? '').trim());
  if (!m) return null;
  const parts = m.slice(1).map(Number);
  return parts.some(p => p > 255) ? null : parts.reduce((a, p) => ((a << 8) | p) >>> 0, 0);
}

// Termii writes times like "2026-12-01 10:09:13". Without a zone they are read as Lagos time, which can only
// make the reply window close early, never late.
function receivedAt(value: unknown, now: number) {
  if (typeof value === 'string' && /^\d{10,13}$/.test(value.trim())) value = Number(value);
  if (typeof value === 'number' && Number.isFinite(value)) value = new Date(value < 1e12 ? value * 1000 : value).toISOString();
  if (typeof value !== 'string' || !value.trim()) return new Date(now).toISOString();
  const text = value.trim().replace(' ', 'T');
  const parsed = Date.parse(/(?:Z|[+-]\d\d:?\d\d)$/.test(text) ? text : `${text}+01:00`);
  if (!Number.isFinite(parsed)) return new Date(now).toISOString();
  if (parsed < now - 90 * 86400000) return null;
  return new Date(Math.min(parsed, now)).toISOString();
}

/** Only WhatsApp messages to Cleer's own device. Delivery reports and SMS are ignored. */
export function parseTermiiEvents(payload: any, account: string, device: string, now = Date.now()) {
  const messages: WhatsAppInbound[] = [];
  if (!account || !/^[A-Za-z0-9-]{8,64}$/.test(device)) throw new Error('WHATSAPP_NOT_READY');
  for (const e of Array.isArray(payload) ? payload : [payload]) {
    if (!e || e.type !== 'inbound') continue;
    const channel = typeof e.channel === 'string' ? e.channel.toLowerCase() : '';
    if (!channel.includes('whatsapp') && e.receiver !== device) continue;
    // Termii's WhatsApp events use camelCase (from, waId, messageId, receivedAt); its SMS-style docs use snake_case.
    let digits = String(e.waId ?? e.from ?? e.sender ?? '').replace(/\D/g, '');
    if (digits.startsWith('0')) digits = `234${digits.slice(1)}`;
    const id = e.messageId ?? e.message_id ?? e.id;
    const at = receivedAt(e.receivedAt ?? e.received_at, now);
    if (!/^[1-9]\d{7,14}$/.test(digits) || (typeof id !== 'string' && typeof id !== 'number') || !String(id).trim() ||
        String(id).length > 200 || !at) continue;
    const raw = typeof e.message === 'string' ? e.message : e.message?.text?.body ?? e.message?.body ?? e.message?.text;
    const choice = typeof raw === 'string' ? termiiChoice(raw) : null;
    const said = choice ? choice.title : raw;
    const body = typeof said === 'string' && said.trim() ? said.slice(0, 4096)
      : '[Message without text received. Ask the customer to describe it in text; attachments are not imported.]';
    const name = typeof e.senderName === 'string' && e.senderName.trim() ? e.senderName.trim().slice(0, 100) : 'WhatsApp customer';
    messages.push({ id: `termii:${id}`, accountId: account, phoneId: device, address: `+${digits}`, name, text: body, at,
      ...(choice ? { choiceId: choice.id } : {}), ...termiiAudio(e), ...termiiPhoto(e) });
  }
  return { messages, statuses: [] };
}

/**
 * A voice note's file link, if the event carries one (Svc-9). Termii documents no media shape, so the usual places are
 * read; only an https link is kept, and wa-media.ts fetches it only from known media hosts. The webhook logs each
 * event's shape (termiiShape), which shows where a real voice note puts it.
 */
export function termiiAudio(e: any): { audio?: { provider: 'termii'; url: string; mime?: string } } {
  const kind = String(e?.messageType ?? e?.message_type ?? e?.message?.type ?? e?.type_of_message ?? '').toLowerCase();
  const m = typeof e?.message === 'object' && e.message ? e.message : {};
  const url = [m.audio?.url, m.audio?.link, m.voice?.url, m.media?.url, m.url, m.mediaUrl, e?.mediaUrl, e?.media_url, e?.media?.url]
    .find(v => typeof v === 'string' && /^https:\/\/[^\s]{8,2000}$/.test(v));
  if (!url || !(['audio', 'voice', 'ptt'].includes(kind) || m.audio || m.voice)) return {};
  const mime = [m.audio?.mime_type, m.audio?.mimeType, m.voice?.mime_type, m.mime_type, m.mimeType, e?.mimeType]
    .find(v => typeof v === 'string' && /^audio\/[a-z0-9.+-]{1,40}(?:;\s*codecs=[a-z0-9.-]{1,20})?$/i.test(v));
  return { audio: { provider: 'termii', url, ...(mime ? { mime: String(mime).toLowerCase() } : {}) } };
}

/** A photo's file link and caption, if the event carries one (same places as a voice note; fetched only from media hosts). */
export function termiiPhoto(e: any): { photo?: { provider: 'termii'; url: string; mime?: string; caption?: string } } {
  const kind = String(e?.messageType ?? e?.message_type ?? e?.message?.type ?? e?.type_of_message ?? '').toLowerCase();
  const m = typeof e?.message === 'object' && e.message ? e.message : {};
  const url = [m.image?.url, m.image?.link, m.media?.url, m.url, m.mediaUrl, e?.mediaUrl, e?.media_url, e?.media?.url]
    .find(v => typeof v === 'string' && /^https:\/\/[^\s]{8,2000}$/.test(v));
  if (!url || !(kind === 'image' || m.image)) return {};
  const mime = [m.image?.mime_type, m.image?.mimeType, m.mime_type, m.mimeType, e?.mimeType].find(v => typeof v === 'string' && /^image\/(jpeg|png|webp)$/i.test(v));
  const caption = [m.image?.caption, m.caption, e?.caption].find(v => typeof v === 'string' && v.trim());
  return { photo: { provider: 'termii', url, ...(mime ? { mime: String(mime).toLowerCase() } : {}),
    ...(caption ? { caption: String(caption).replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, 300) } : {}) } };
}

/** Termii hands a tapped button or list row over as text: "Type: button_reply | Title: Yes | ID: wa_yes" (seen 2026-12-01). */
export function termiiChoice(text: string): { id: string; title: string } | null {
  const m = /^Type:\s*(?:button_reply|list_reply)\s*\|\s*Title:\s*(.*?)\s*\|\s*ID:\s*([A-Za-z0-9_:.-]{1,200})\s*(?:\||$)/.exec(text.trim());
  return m ? { id: m[2], title: m[1].slice(0, 100) || m[2] } : null;
}

export type WhatsAppOption = { id: string; title: string; description?: string };
/** A picture with the text as its caption, for the few messages that carry Cleer branding. */
export type WhatsAppImage = { kind: 'image'; url: string };
/** Buttons (up to 3) or a list (up to 10 rows), in the request shape Termii accepted on 2026-12-01. */
export type WhatsAppInteractive =
  | { kind: 'buttons'; body: string; header?: string; footer?: string; options: WhatsAppOption[] }
  | { kind: 'list'; body: string; button: string; footer?: string; sections: { title: string; options: WhatsAppOption[] }[] };

const cut = (s: string, n: number) => s.length > n ? `${s.slice(0, n - 1)}…` : s;
export function termiiInteractiveBody(m: WhatsAppInteractive) {
  if (m.kind === 'buttons') {
    if (!m.options.length || m.options.length > 3) throw new Error('WHATSAPP_REPLY_INVALID');
    return { type: 'interactive', interactive_type: 'button', ...(m.header ? { header_text: cut(m.header, 60) } : {}),
      body_text: cut(m.body, 1024), ...(m.footer ? { footer_text: cut(m.footer, 60) } : {}),
      buttons: m.options.map(o => ({ id: o.id, title: cut(o.title, 20) })) };
  }
  const rows = m.sections.reduce((n, s) => n + s.options.length, 0);
  if (!rows || rows > 10) throw new Error('WHATSAPP_REPLY_INVALID');
  return { type: 'interactive', interactive_type: 'list', body_text: cut(m.body, 1024), button_text: cut(m.button, 20),
    ...(m.footer ? { footer_text: cut(m.footer, 60) } : {}),
    sections: m.sections.map(s => ({ title: cut(s.title, 24), rows: s.options.map(o => ({ id: o.id, title: cut(o.title, 24),
      ...(o.description ? { description: cut(o.description, 72) } : {}) })) })) };
}

/** A reply with buttons or a list. Same 24-hour rule and acceptance check as a text reply. */
export async function sendTermiiWhatsAppInteractive(to: string, message: WhatsAppInteractive,
  source: Record<string, string | undefined> = process.env, request: typeof fetch = fetch) {
  if (source.WHATSAPP_SUPPORT_ENABLED !== 'true') throw new Error('WHATSAPP_SUPPORT_NOT_READY');
  const c = termiiWhatsAppConfig(source);
  if (!/^\+[1-9]\d{7,14}$/.test(to)) throw new Error('WHATSAPP_REPLY_INVALID');
  const response = await post(`${c.base}/api/whatsapp/freeform`,
    { api_key: c.key, device_id: c.device, phone_number: to.slice(1), ...termiiInteractiveBody(message) }, request);
  if (!response.ok) throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED');
  return accepted(response);
}

/** A branded picture with the message as its caption (links in a caption are tappable). Same rules as a text reply. */
export async function sendTermiiWhatsAppImage(to: string, mediaUrl: string, caption: string,
  source: Record<string, string | undefined> = process.env, request: typeof fetch = fetch) {
  if (source.WHATSAPP_SUPPORT_ENABLED !== 'true') throw new Error('WHATSAPP_SUPPORT_NOT_READY');
  const c = termiiWhatsAppConfig(source);
  if (!/^\+[1-9]\d{7,14}$/.test(to) || !/^https:\/\/[^\s]+\.(png|jpe?g)$/i.test(mediaUrl) || caption.length > 1024) throw new Error('WHATSAPP_REPLY_INVALID');
  // Termii fetches the picture before sending, so it gets longer. A timeout is unconfirmed (the card may still arrive);
  // only a clear refusal is WHATSAPP_MEDIA_REFUSED, which the caller may send again as plain text. Sending the words
  // again after a timeout is what made the card turn up after its own message.
  const response = await post(`${c.base}/api/whatsapp/freeform`,
    { api_key: c.key, device_id: c.device, phone_number: to.slice(1), type: 'image', media_url: mediaUrl, caption }, request, RULES.whatsapp.mediaTimeoutMs);
  if (!response.ok) throw new Error('WHATSAPP_MEDIA_REFUSED');
  let result: any;
  try { result = await response.clone().json(); } catch { throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED'); }
  if (result?.code !== undefined && result.code !== 'ok') throw new Error('WHATSAPP_MEDIA_REFUSED');
  return accepted(response);
}

/** An approved template. The only kind of message WhatsApp allows outside the 24-hour window. */
export async function sendTermiiWhatsAppTemplate(to: string, templateId: string, data: Record<string, string>,
  source: Record<string, string | undefined> = process.env, request: typeof fetch = fetch) {
  const c = termiiWhatsAppConfig(source);
  if (!/^\+[1-9]\d{7,14}$/.test(to) || !/^[A-Za-z0-9-]{4,64}$/.test(templateId)) throw new Error('WHATSAPP_REPLY_INVALID');
  const clean = Object.fromEntries(Object.entries(data).map(([k, v]) => [k, String(v).replace(/[\n\t]+/g, ' ').replace(/ {4,}/g, '   ').slice(0, 300)]));
  const response = await post(`${c.base}/api/send/template`,
    { api_key: c.key, device_id: c.device, template_id: templateId, phone_number: to.slice(1), data: clean }, request);
  if (!response.ok) throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED');
  return accepted(response);
}

/**
 * An approved template whose header is a picture (the deal card), through Termii's media template endpoint. The picture
 * is fetched by Termii, so it must be an https PNG or JPEG. Same acceptance check and no automatic retry, as above.
 */
export async function sendTermiiWhatsAppTemplateMedia(to: string, templateId: string, data: Record<string, string>, mediaUrl: string,
  source: Record<string, string | undefined> = process.env, request: typeof fetch = fetch) {
  const c = termiiWhatsAppConfig(source);
  if (!/^\+[1-9]\d{7,14}$/.test(to) || !/^[A-Za-z0-9-]{4,64}$/.test(templateId) || !/^https:\/\/[^\s]+\.(png|jpe?g)$/i.test(mediaUrl)) throw new Error('WHATSAPP_REPLY_INVALID');
  const clean = Object.fromEntries(Object.entries(data).map(([k, v]) => [k, String(v).replace(/[\n\t]+/g, ' ').replace(/ {4,}/g, '   ').slice(0, 300)]));
  const response = await post(`${c.base}/api/send/template/media`,
    { api_key: c.key, device_id: c.device, template_id: templateId, phone_number: to.slice(1), data: clean, media: { url: mediaUrl, caption: 'Cleer' } },
    request, RULES.whatsapp.mediaTimeoutMs);
  if (!response.ok) throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED');
  return accepted(response);
}
