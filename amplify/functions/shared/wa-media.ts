import { metaWhatsAppConfig } from './meta-whatsapp';
import { VOICE_NOTE } from './speech';
import type { WhatsAppAudio, WhatsAppPhoto } from './whatsapp-support';

/**
 * Fetching a WhatsApp voice note (Svc-9). Only from the provider's own media hosts, over https, never following a
 * redirect to anywhere else, and never more than VOICE_NOTE.maxBytes. Cleer's Meta token is only ever sent to Meta.
 */
type Env = Record<string, string | undefined>;
const fail = (code: string): never => { throw new Error(code); };

/** Where provider media is served from. Anything else is refused, so a crafted event can't make Cleer fetch other URLs. */
export function mediaHostAllowed(url: string, provider: 'meta' | 'termii'): boolean {
  let u: URL;
  try { u = new URL(url); } catch { return false; }
  if (u.protocol !== 'https:' || u.username || u.password || u.port) return false;
  const h = u.hostname.toLowerCase();
  const meta = h === 'lookaside.fbsbx.com' || h.endsWith('.whatsapp.net') || h.endsWith('.fbcdn.net');
  if (provider === 'meta') return meta;
  return meta || h === 'termii.com' || h.endsWith('.termii.com') || /^[a-z0-9.-]+\.s3[.-](?:[a-z0-9-]+\.)?amazonaws\.com$/.test(h);
}

async function readCapped(response: Response): Promise<Buffer> {
  const length = Number(response.headers.get('content-length') ?? '0');
  if (length > VOICE_NOTE.maxBytes) fail('AUDIO_TOO_LONG');
  const bytes = Buffer.from(await response.arrayBuffer());
  if (!bytes.length) fail('AUDIO_UNAVAILABLE');
  if (bytes.length > VOICE_NOTE.maxBytes) fail('AUDIO_TOO_LONG');
  return bytes;
}

async function get(url: string, headers: Record<string, string>, request: typeof fetch) {
  let r: Response;
  try { r = await request(url, { method: 'GET', redirect: 'error', headers, signal: AbortSignal.timeout(8000) }); }
  catch { return fail('AUDIO_UNAVAILABLE'); }
  if (!r.ok) fail('AUDIO_UNAVAILABLE');
  return r;
}

/** The voice note's bytes and mime type. Throws AUDIO_UNAVAILABLE, AUDIO_TOO_LONG or WHATSAPP_NOT_READY. */
export async function fetchWhatsAppAudio(audio: WhatsAppAudio, source: Env = process.env, request: typeof fetch = fetch): Promise<{ bytes: Buffer; mime: string }> {
  if (audio.provider === 'meta') {
    const c = metaWhatsAppConfig(source);
    if (!/^\d{1,40}$/.test(audio.mediaId)) fail('AUDIO_UNAVAILABLE');
    const version = /^\/(v\d+\.0)\//.exec(new URL(c.url).pathname)![1];
    const auth = { Authorization: `Bearer ${c.token}` };
    const info: any = await (await get(`https://graph.facebook.com/${version}/${audio.mediaId}`, auth, request)).json().catch(() => null);
    if (typeof info?.url !== 'string' || !mediaHostAllowed(info.url, 'meta')) fail('AUDIO_UNAVAILABLE');
    if (Number(info.file_size ?? 0) > VOICE_NOTE.maxBytes) fail('AUDIO_TOO_LONG');
    const file = await get(info.url, auth, request);
    return { bytes: await readCapped(file), mime: String(info.mime_type ?? audio.mime ?? 'audio/ogg') };
  }
  if (!mediaHostAllowed(audio.url, 'termii')) {
    console.warn('WhatsApp voice note host refused', new URL(audio.url).hostname.slice(0, 80));
    fail('AUDIO_UNAVAILABLE');
  }
  const file = await get(audio.url, {}, request);
  return { bytes: await readCapped(file), mime: String(audio.mime ?? file.headers.get('content-type') ?? 'audio/ogg') };
}

/** A photo's bytes (a seller adding a shop item), from the provider's media hosts only, at most `maxBytes`. Throws PHOTO_UNAVAILABLE. */
export async function fetchWhatsAppPhoto(photo: WhatsAppPhoto, maxBytes: number, source: Env = process.env, request: typeof fetch = fetch): Promise<{ bytes: Buffer; mime: string }> {
  const capped = async (r: Response) => {
    if (Number(r.headers.get('content-length') ?? '0') > maxBytes) fail('PHOTO_UNAVAILABLE');
    const bytes = Buffer.from(await r.arrayBuffer());
    if (!bytes.length || bytes.length > maxBytes) fail('PHOTO_UNAVAILABLE');
    return bytes;
  };
  const load = async (url: string, headers: Record<string, string>) => {
    try { const r = await request(url, { method: 'GET', redirect: 'error', headers, signal: AbortSignal.timeout(8000) }); if (r.ok) return r; } catch { /* below */ }
    return fail('PHOTO_UNAVAILABLE');
  };
  if (photo.provider === 'meta') {
    const c = metaWhatsAppConfig(source);
    if (!/^\d{1,40}$/.test(photo.mediaId)) fail('PHOTO_UNAVAILABLE');
    const version = /^\/(v\d+\.0)\//.exec(new URL(c.url).pathname)![1];
    const auth = { Authorization: `Bearer ${c.token}` };
    const info: any = await (await load(`https://graph.facebook.com/${version}/${photo.mediaId}`, auth)).json().catch(() => null);
    if (typeof info?.url !== 'string' || !mediaHostAllowed(info.url, 'meta') || Number(info.file_size ?? 0) > maxBytes) fail('PHOTO_UNAVAILABLE');
    return { bytes: await capped(await load(info.url, auth)), mime: String(info.mime_type ?? photo.mime ?? '') };
  }
  if (!mediaHostAllowed(photo.url, 'termii')) fail('PHOTO_UNAVAILABLE');
  const file = await load(photo.url, {});
  return { bytes: await capped(file), mime: String(photo.mime ?? file.headers.get('content-type') ?? '') };
}
