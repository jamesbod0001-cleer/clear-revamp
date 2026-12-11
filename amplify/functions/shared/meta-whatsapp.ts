/** Direct Meta Cloud API only: never send a bearer token to a provider-supplied host. */
export function metaWhatsAppConfig(source: Record<string, string | undefined> = process.env) {
  const raw = source.WHATSAPP_OTP_URL ?? '';
  let url: URL;
  try { url = new URL(raw); } catch { throw new Error('WHATSAPP_NOT_READY'); }
  if (url.origin !== 'https://graph.facebook.com' || url.username || url.password || url.search || url.hash ||
      !/^\/v\d+\.0\/\d+\/messages$/.test(url.pathname)) throw new Error('WHATSAPP_NOT_READY');
  const token = source.WHATSAPP_API_KEY?.trim();
  const template = source.WHATSAPP_OTP_TEMPLATE ?? 'cleer_otp';
  const language = source.WHATSAPP_OTP_LANGUAGE ?? 'en';
  if (!token || token === 'not-used-in-testing' || /\s/.test(token) ||
      !/^[a-z0-9_]{1,512}$/.test(template) || !/^[a-z]{2,3}(?:_[A-Z]{2})?$/.test(language)) throw new Error('WHATSAPP_NOT_READY');
  return { url: url.href, token, template, language };
}

export async function sendMetaWhatsAppSupport(to: string, text: string, callback: string,
  source: Record<string, string | undefined> = process.env, request: typeof fetch = fetch) {
  if (source.WHATSAPP_SUPPORT_ENABLED !== 'true') throw new Error('WHATSAPP_SUPPORT_NOT_READY');
  const c = metaWhatsAppConfig(source);
  const recipient = /^\+[1-9]\d{7,14}$/.test(to) ? { to } : /^US\.(?:ENT\.)?\d{1,40}$/.test(to) ? { recipient: to } : null;
  if (!recipient || !text.trim() || text.length > 4096 || !/^waout_[a-f0-9]{64}$/.test(callback)) throw new Error('WHATSAPP_REPLY_INVALID');
  return sendMetaMessage(c, { messaging_product: 'whatsapp', recipient_type: 'individual', ...recipient,
    type: 'text', text: { body: text, preview_url: false }, biz_opaque_callback_data: callback }, request);
}

async function sendMetaMessage(c: ReturnType<typeof metaWhatsAppConfig>, payload: unknown, request: typeof fetch) {
  let response: Response;
  try {
    response = await request(c.url, { method: 'POST', redirect: 'error', signal: AbortSignal.timeout(8000),
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${c.token}` }, body: JSON.stringify(payload) });
  } catch { throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED'); }
  // A non-2xx response may also be ambiguous (for example, a proxy error after acceptance).
  if (!response.ok) throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED');
  let result: any;
  try { result = await response.json(); } catch { throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED'); }
  if (result?.error || result?.messaging_product !== 'whatsapp' ||
    typeof result?.messages?.[0]?.id !== 'string' || !result.messages[0].id.startsWith('wamid.')) throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED');
  return { messageId: result.messages[0].id as string };
}

export async function sendMetaWhatsAppOtp(to: string, code: string,
  source: Record<string, string | undefined> = process.env, request: typeof fetch = fetch) {
  if (source.WHATSAPP_OTP_ENABLED !== 'true') throw new Error('WHATSAPP_NOT_READY');
  const c = metaWhatsAppConfig(source);
  if (!/^\+[1-9]\d{7,14}$/.test(to) || !/^\d{6}$/.test(code)) throw new Error('WHATSAPP_OTP_INVALID');
  let response: Response;
  try {
    response = await request(c.url, {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(8000),
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${c.token}` },
      body: JSON.stringify({
        messaging_product: 'whatsapp', recipient_type: 'individual', to: to.slice(1), type: 'template',
        template: { name: c.template, language: { code: c.language }, components: [
          { type: 'body', parameters: [{ type: 'text', text: code }] },
          { type: 'button', sub_type: 'url', index: '0', parameters: [{ type: 'text', text: code }] },
        ] },
      }),
    });
  } catch { throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED'); }
  // Do not retry automatically: a timeout can occur after Meta accepted the message.
  if (!response.ok) throw new Error(`WHATSAPP_DELIVERY_REJECTED_${response.status}`);
  let result: any;
  try { result = await response.json(); } catch { throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED'); }
  if (result?.error || result?.messaging_product !== 'whatsapp' ||
      typeof result?.messages?.[0]?.id !== 'string' || !result.messages[0].id.startsWith('wamid.')) {
    throw new Error('WHATSAPP_DELIVERY_UNCONFIRMED');
  }
  return { messageId: result.messages[0].id as string }; // Accepted, not evidence of handset delivery.
}

/**
 * An approved template with body parameters in order: the only message WhatsApp allows to someone who hasn't written to
 * Cleer in the last 24 hours (Svc-9's deal invite). Returns Meta's message id; that is acceptance, not delivery.
 */
export async function sendMetaWhatsAppTemplate(to: string, name: string, language: string, params: string[],
  source: Record<string, string | undefined> = process.env, request: typeof fetch = fetch, headerImage?: string) {
  const c = metaWhatsAppConfig(source);
  if (!/^\+[1-9]\d{7,14}$/.test(to) || !/^[a-z0-9_]{1,512}$/.test(name) || !/^[a-z]{2,3}(?:_[A-Z]{2})?$/.test(language) || params.length > 10 ||
    (headerImage !== undefined && !/^https:\/\/[^\s]+\.(png|jpe?g)$/i.test(headerImage))) throw new Error('WHATSAPP_REPLY_INVALID');
  const clean = params.map(p => String(p).replace(/[\n\t]+/g, ' ').replace(/ {4,}/g, '   ').slice(0, 300));
  return sendMetaMessage(c, { messaging_product: 'whatsapp', recipient_type: 'individual', to: to.slice(1), type: 'template',
    template: { name, language: { code: language }, components: [
      // A template approved with a picture header (the deal card) takes the picture with each message.
      ...(headerImage ? [{ type: 'header', parameters: [{ type: 'image', image: { link: headerImage } }] }] : []),
      { type: 'body', parameters: clean.map(text => ({ type: 'text', text })) }] } }, request);
}
