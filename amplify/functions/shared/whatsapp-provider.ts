import { metaWhatsAppConfig, sendMetaWhatsAppOtp, sendMetaWhatsAppSupport } from './meta-whatsapp';
import { sendTermiiWhatsAppImage, sendTermiiWhatsAppInteractive, sendTermiiWhatsAppOtp, sendTermiiWhatsAppSupport, termiiWhatsAppConfig,
  type WhatsAppImage, type WhatsAppInteractive } from './termii-whatsapp';

type Env = Record<string, string | undefined>;
/** WHATSAPP_PROVIDER picks who carries Cleer's WhatsApp messages: Meta directly, or Termii. */
export const whatsappProvider = (source: Env = process.env) => source.WHATSAPP_PROVIDER === 'termii' ? 'termii' : 'meta';

export function whatsappOtpReady(source: Env = process.env) {
  if (source.WHATSAPP_OTP_ENABLED !== 'true') return false;
  try {
    if (whatsappProvider(source) === 'termii') return /^[A-Za-z0-9-]{4,64}$/.test(termiiWhatsAppConfig(source).template);
    metaWhatsAppConfig(source); return true;
  } catch { return false; }
}

/** The number (Meta) or device (Termii) replies go out from, so a thread is only answered from the line it came in on. */
export function whatsappSender(source: Env = process.env) {
  if (whatsappProvider(source) === 'termii') return termiiWhatsAppConfig(source).device;
  const match = /\/(\d+)\/messages$/.exec(new URL(metaWhatsAppConfig(source).url).pathname);
  if (!match) throw new Error('WHATSAPP_NOT_READY');
  return match[1];
}

export const sendWhatsAppOtp = (to: string, code: string, source: Env = process.env, request: typeof fetch = fetch) =>
  whatsappProvider(source) === 'termii' ? sendTermiiWhatsAppOtp(to, code, source, request) : sendMetaWhatsAppOtp(to, code, source, request);

export const sendWhatsAppSupport = (to: string, text: string, callback: string, source: Env = process.env, request: typeof fetch = fetch) =>
  whatsappProvider(source) === 'termii' ? sendTermiiWhatsAppSupport(to, text, callback, source, request)
    : sendMetaWhatsAppSupport(to, text, callback, source, request);

/**
 * Buttons, a list or a branded picture on Termii. Meta's direct API has no sender for these here, so it gets the text.
 * A picture that Termii clearly refuses falls back to the same words as plain text, so the customer still gets the message.
 * A picture that timed out is not repeated as text: it may still arrive, and would then land after its own words.
 */
export const sendWhatsAppReply = async (to: string, text: string, callback: string, source: Env = process.env,
  rich?: WhatsAppInteractive | WhatsAppImage, request: typeof fetch = fetch) => {
  if (rich && whatsappProvider(source) === 'termii') {
    if (rich.kind !== 'image') return sendTermiiWhatsAppInteractive(to, rich, source, request);
    try { return await sendTermiiWhatsAppImage(to, rich.url, text, source, request); }
    // Only a picture Termii clearly refused goes again as text. Anything unconfirmed may still arrive, so it isn't repeated.
    catch (e: any) { if (String(e?.message) !== 'WHATSAPP_MEDIA_REFUSED') throw e; }
  }
  return sendWhatsAppSupport(to, text, callback, source, request);
};
