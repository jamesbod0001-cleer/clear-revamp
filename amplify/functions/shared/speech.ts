import { BedrockRuntimeClient, InvokeModelCommand } from '@aws-sdk/client-bedrock-runtime';
import { withinRateLimit } from './rate-limit';

/**
 * Speech to text on the server, so the mic works in every browser and on every phone (browser speech engines only
 * exist in Chrome and Safari). The app records up to 15 seconds of WAV; Bedrock's Voxtral model returns the words.
 * Audio is sent for transcription only and is not stored.
 */
const fail = (code: string, msg?: string): never => { const e = new Error(msg ? `${code}|${msg}` : code); e.name = code; throw e; };
export const SPEECH = { model: 'mistral.voxtral-small-24b-2507', maxBytes: 600_000, perUserDay: 80, perIpHour: 12, globalPerDay: 4000 } as const;

type Transcriber = (wav: Buffer) => Promise<string>;
const bedrock = new BedrockRuntimeClient({});

async function voxtral(wav: Buffer): Promise<string> {
  const body = {
    messages: [{ role: 'user', content: [
      { type: 'input_audio', input_audio: { data: wav.toString('base64'), format: 'wav' } },
      // Wording tested on English and Pidgin clips: naming a language made the model rephrase into it.
      { type: 'text', text: 'Transcribe this recording word for word, exactly as spoken. Do not translate or rephrase. Output only the transcript. If nobody is speaking, output [none].' },
    ] }],
    max_tokens: 200, temperature: 0,
  };
  const r = await bedrock.send(new InvokeModelCommand({ modelId: process.env.SPEECH_MODEL_ID || SPEECH.model, contentType: 'application/json', body: JSON.stringify(body) }));
  const out = JSON.parse(Buffer.from(r.body).toString('utf8'));
  return String(out?.choices?.[0]?.message?.content ?? '');
}

/** A real WAV file within the size limit, or a clear refusal. */
export function decodeWav(audio: unknown): Buffer {
  if (typeof audio !== 'string' || audio.length < 200 || audio.length > Math.ceil(SPEECH.maxBytes * 4 / 3) + 8) fail('INVALID_AUDIO', 'Record up to 15 seconds and try again.');
  const wav = Buffer.from(audio as string, 'base64');
  if (wav.length > SPEECH.maxBytes || wav.subarray(0, 4).toString('ascii') !== 'RIFF' || wav.subarray(8, 12).toString('ascii') !== 'WAVE') fail('INVALID_AUDIO', 'We couldn’t read that recording. Try again.');
  return wav;
}

/** True when the recording is silence or near it. The model invents text from silence, so it never sees these. */
export function isSilent(wav: Buffer): boolean {
  const pcm = wav.subarray(44);
  const n = Math.floor(pcm.length / 2);
  if (n < 4000) return true; // under a quarter of a second
  let peak = 0, sum = 0;
  for (let i = 0; i < n; i++) { const v = pcm.readInt16LE(i * 2); const a = v < 0 ? -v : v; if (a > peak) peak = a; sum += v * v; }
  return peak < 700 || Math.sqrt(sum / n) < 120;
}

/**
 * Words spoken in the recording. `who` is the signed-in user, or an IP for signed-out visitors.
 * Limits: per person, per IP, and a daily total, so the mic can't be used to run up a bill.
 */
export async function transcribeSpeech(audio: unknown, who: { sub?: string; ip?: string | null }, transcribe: Transcriber = voxtral, limit = withinRateLimit): Promise<string> {
  const wav = decodeWav(audio);
  if (isSilent(wav)) return '';
  const allowed = who.sub
    ? await limit('speechUser', who.sub, SPEECH.perUserDay, 86_400)
    : !!who.ip && await limit('speechIp', who.ip, SPEECH.perIpHour, 3600);
  if (!allowed) fail('TOO_MANY', 'You’ve used the mic a lot. Type instead, or try again later.');
  if (!(await limit('speechAll', 'all', SPEECH.globalPerDay, 86_400))) fail('VOICE_UNAVAILABLE', 'Voice is busy right now. Type instead.');
  let text = '';
  try {
    text = await transcribe(wav);
  } catch (e) {
    console.warn('SPEECH_FAILED', (e as Error)?.name);
    fail('VOICE_UNAVAILABLE', 'We couldn’t hear that. Try again or type instead.');
  }
  // A transcript of a 15-second clip is short, single-line text. Anything else is the model talking, not the speaker.
  if (/\[none\]/i.test(text) || text.length > 400 || /\n\s*\n|\*\*|^#|^\d+\.\s/m.test(text)) return '';
  // The model sometimes wraps the words in quotes.
  return text.replace(/\s+/g, ' ').trim().replace(/^["“'‘]+|["”'’]+$/g, '').slice(0, 400);
}
