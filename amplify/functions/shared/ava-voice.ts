/**
 * Ava's own voice: a natural Nigerian English voice (Azure Speech, "Ezinne" by default) in place of the phone's robotic
 * one. The server turns a line into MP3 and the app plays it; with no key, a failed call or a slow one, the app falls
 * back to the phone's voice, so Ava always speaks.
 *
 * Config, not code: the key is the backend secret AZURE_SPEECH_KEY, and AZURE_SPEECH_REGION / AVA_VOICE_NAME are
 * environment settings. The Azure free tier (F0) covers 0.5 million characters a month (December 2026 price page).
 */
export const AVA_VOICE = {
  voice: 'en-NG-EzinneNeural',
  format: 'audio-24khz-48kbitrate-mono-mp3',
  maxChars: 240,
  // Ava waits this long for the voice, then speaks with the phone's.
  timeoutMs: 2500,
  // Lines Ava says often ("Hi, I'm Ava...") are made once per warm server.
  cacheSize: 40,
  // Lines the app asks for, besides Ava's follow-ups: a search says two or three.
  sayPerUserDay: 150, sayPerIpHour: 40,
} as const;

type Env = Record<string, string | undefined>;
type Fetch = (url: string, init: { method: string; headers: Record<string, string>; body: string; signal: AbortSignal }) =>
  Promise<{ ok: boolean; status: number; arrayBuffer(): Promise<ArrayBuffer> }>;

/** The voice settings, or null when Ava's voice is off (no key or region yet). */
export function voiceConfig(env: Env = process.env): { key: string; region: string; voice: string } | null {
  const key = (env.AZURE_SPEECH_KEY ?? '').trim(), region = (env.AZURE_SPEECH_REGION ?? '').trim().toLowerCase();
  const voice = (env.AVA_VOICE_NAME ?? '').trim() || AVA_VOICE.voice;
  // A placeholder secret ("none") keeps deploys working before the account exists.
  if (key.length < 20 || !/^[a-z0-9]+$/.test(region) || !/^[a-z]{2,3}-[A-Z]{2}-[A-Za-z]+Neural$/.test(voice)) return null;
  return { key, region, voice };
}

const XML: Record<string, string> = { '<': '&lt;', '>': '&gt;', '&': '&amp;', "'": '&apos;', '"': '&quot;' };
const xml = (s: string) => s.replace(/[<>&'"]/g, (c) => XML[c]);

export function avaSsml(text: string, voice: string): string {
  const lang = voice.split('-').slice(0, 2).join('-');
  return `<speak version="1.0" xml:lang="${lang}"><voice name="${xml(voice)}">${xml(text)}</voice></speak>`;
}

const tidy = (v: unknown) => (typeof v === 'string' ? v.replace(/\s+/g, ' ').trim() : '');

/** A line the app may ask Ava to say: short, plain words, nothing that reads out a link, an address or a long number. */
export function sayable(v: unknown): string | null {
  const s = tidy(v);
  if (s.length < 2 || s.length > AVA_VOICE.maxChars) return null;
  if (/https?:|www\.|@|<|>|\d{5,}/i.test(s)) return null;
  return s;
}

const cache = new Map<string, string>();

/** Ava saying [text]: base64 MP3, or null when her voice is off or Azure didn't answer in time. Never throws. */
export async function avaVoice(text: unknown, { env = process.env, fetchFn = fetch as unknown as Fetch, timeoutMs = AVA_VOICE.timeoutMs }:
  { env?: Env; fetchFn?: Fetch; timeoutMs?: number } = {}): Promise<string | null> {
  const line = tidy(text), config = voiceConfig(env);
  if (!config || !line || line.length > AVA_VOICE.maxChars) return null;
  const id = `${config.voice}|${line}`;
  const hit = cache.get(id);
  if (hit) return hit;
  try {
    const res = await fetchFn(`https://${config.region}.tts.speech.microsoft.com/cognitiveservices/v1`, {
      method: 'POST',
      headers: { 'Ocp-Apim-Subscription-Key': config.key, 'Content-Type': 'application/ssml+xml', 'X-Microsoft-OutputFormat': AVA_VOICE.format, 'User-Agent': 'cleer-ava' },
      body: avaSsml(line, config.voice),
      signal: AbortSignal.timeout(timeoutMs),
    });
    if (!res.ok) {
      console.warn(JSON.stringify({ msg: 'avaVoice', status: res.status }));
      return null;
    }
    const audio = Buffer.from(await res.arrayBuffer()).toString('base64');
    if (!audio) return null;
    if (cache.size >= AVA_VOICE.cacheSize) cache.delete(cache.keys().next().value as string);
    cache.set(id, audio);
    return audio;
  } catch (e) {
    console.warn(JSON.stringify({ msg: 'avaVoice', error: (e as Error).name }));
    return null;
  }
}

/** Test helper: forget the lines made so far. */
export function forgetAvaVoice() {
  cache.clear();
}
