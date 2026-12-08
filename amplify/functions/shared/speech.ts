import { BedrockRuntimeClient, InvokeModelCommand } from '@aws-sdk/client-bedrock-runtime';
import { withinRateLimit } from './rate-limit';

/**
 * Speech to text on the server, so the mic works in every browser and on every phone (browser speech engines only
 * exist in Chrome and Safari). The app records up to 15 seconds of WAV; Bedrock's Voxtral model returns the words.
 * Audio is sent for transcription only and is not stored.
 */
const fail = (code: string, msg?: string): never => { const e = new Error(msg ? `${code}|${msg}` : code); e.name = code; throw e; };
export const SPEECH = { model: 'mistral.voxtral-small-24b-2507', maxBytes: 600_000, perUserDay: 80, perIpHour: 12, globalPerDay: 4000,
  // Live words while someone is still speaking (Ava): up to 6 short calls per recording, counted apart from searches.
  previewPerUserDay: 400, previewPerIpHour: 40, previewGlobalPerDay: 15_000 } as const;

type Transcriber = (wav: Buffer, prompt: string) => Promise<string>;
const bedrock = new BedrockRuntimeClient({});

/**
 * Two wordings of the same request. Tested on real clips (November 2026): offering the model a "nobody is speaking"
 * answer made it give that answer for short product names such as "iPhone 15", and without it the model invents a
 * sentence from background noise. Invented text differs between wordings while real speech comes back the same,
 * so a transcript only counts when both agree.
 */
export const SPEECH_PROMPTS = [
  'Transcribe the speech in this recording word for word. Output only the transcript, with no other text.',
  'Transcribe this recording word for word, exactly as spoken. Do not translate or rephrase. Output only the transcript.',
] as const;

async function voxtral(wav: Buffer, prompt: string): Promise<string> {
  const body = {
    messages: [{ role: 'user', content: [
      { type: 'input_audio', input_audio: { data: wav.toString('base64'), format: 'wav' } },
      // Naming a language made the model rephrase into it, so neither wording does.
      { type: 'text', text: prompt },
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

/** True when the recording is silence, near it, or one steady sound with no speech. The model invents text from these, so it never sees them. */
export function isSilent(wav: Buffer): boolean {
  const pcm = wav.subarray(44);
  const n = Math.floor(pcm.length / 2);
  if (n < 4000) return true; // under a quarter of a second
  let peak = 0, sum = 0;
  for (let i = 0; i < n; i++) { const v = pcm.readInt16LE(i * 2); const a = v < 0 ? -v : v; if (a > peak) peak = a; sum += v * v; }
  if (peak < 700 || Math.sqrt(sum / n) < 120) return true;
  // Speech rises and falls; a fan, generator hum or hiss stays level. Loudness is measured in 50 ms steps:
  // on test clips speech varied by 50% or more of its average and steady noise by under 5%.
  const step = 800, levels: number[] = [];
  for (let from = 0; from + step <= n; from += step) {
    let total = 0;
    for (let i = from; i < from + step; i++) { const v = pcm.readInt16LE(i * 2); total += v * v; }
    levels.push(Math.sqrt(total / step));
  }
  const mean = levels.reduce((t, v) => t + v, 0) / levels.length;
  const spread = Math.sqrt(levels.reduce((t, v) => t + (v - mean) ** 2, 0) / levels.length);
  return spread / mean < 0.15;
}

/** Words spoken in the recording, or '' when nothing was heard. See hearSpeech. */
export async function transcribeSpeech(audio: unknown, who: { sub?: string; ip?: string | null }, transcribe: Transcriber = voxtral, limit = withinRateLimit): Promise<string> {
  return (await hearSpeech(audio, who, transcribe, limit)).text;
}

/**
 * Words spoken in the recording. `who` is the signed-in user, or an IP for signed-out visitors.
 * Limits: per person, per IP, and a daily total, so the mic can't be used to run up a bill.
 * When the two wordings disagree the best guess still comes back, marked unsure, so the person can correct it
 * instead of being told nothing was heard. Real voices with accents and background noise disagree often.
 */
export async function hearSpeech(audio: unknown, who: { sub?: string; ip?: string | null }, transcribe: Transcriber = voxtral, limit = withinRateLimit): Promise<{ text: string; unsure: boolean }> {
  const wav = decodeWav(audio);
  if (isSilent(wav)) return { text: '', unsure: false };
  const allowed = who.sub
    ? await limit('speechUser', who.sub, SPEECH.perUserDay, 86_400)
    : !!who.ip && await limit('speechIp', who.ip, SPEECH.perIpHour, 3600);
  if (!allowed) fail('TOO_MANY', 'You’ve used the mic a lot. Type instead, or try again later.');
  if (!(await limit('speechAll', 'all', SPEECH.globalPerDay, 86_400))) fail('VOICE_UNAVAILABLE', 'Voice is busy right now. Type instead.');
  let heard: string[] = [];
  try {
    heard = await Promise.all(SPEECH_PROMPTS.map(prompt => transcribe(wav, prompt)));
  } catch (e) {
    console.warn('SPEECH_FAILED', (e as Error)?.name);
    fail('VOICE_UNAVAILABLE', 'We couldn’t hear that. Try again or type instead.');
  }
  const [first, second] = heard.map(tidyTranscript);
  if (first && second && sameWords(first, second)) return { text: first, unsure: false };
  // Invented text from noise tends to be a long sentence, while a search is a few words, so the shorter one is the guess.
  const guesses = [first, second].filter(Boolean).sort((a, b) => a.split(' ').length - b.split(' ').length);
  return { text: guesses[0] ?? '', unsure: !!guesses[0] };
}

/**
 * The words so far, shown while the person is still speaking. One wording and no agreement check: it is only a
 * preview, and the full check runs on the finished recording. Never fails: over a limit, or on any error, it returns
 * '' and the app simply shows no live words.
 */
export async function previewSpeech(audio: unknown, who: { sub?: string; ip?: string | null }, transcribe: Transcriber = voxtral, limit = withinRateLimit): Promise<string> {
  try {
    const wav = decodeWav(audio);
    if (isSilent(wav)) return '';
    const allowed = who.sub
      ? await limit('speechPreviewUser', who.sub, SPEECH.previewPerUserDay, 86_400)
      : !!who.ip && await limit('speechPreviewIp', who.ip, SPEECH.previewPerIpHour, 3600);
    if (!allowed || !(await limit('speechPreviewAll', 'all', SPEECH.previewGlobalPerDay, 86_400))) return '';
    return tidyTranscript(await transcribe(wav, SPEECH_PROMPTS[0])).slice(0, 200);
  } catch {
    return '';
  }
}

/** The transcript as plain text, or '' when the reply is the model talking and not the speaker. */
function tidyTranscript(text: string): string {
  // A transcript of a 15-second clip is short, single-line text.
  if (/\[none\]/i.test(text) || text.length > 400 || /\n\s*\n|\*\*|^#|^\d+\.\s/m.test(text)) return '';
  // The model sometimes wraps the words in quotes.
  return text.replace(/\s+/g, ' ').trim().replace(/^["“'‘]+|["”'’]+$/g, '').slice(0, 400);
}

/** True when two transcripts are of the same speech: at least half of all their words are shared. */
export function sameWords(a: string, b: string): boolean {
  const words = (v: string) => new Set(v.normalize('NFKC').toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? []);
  const x = words(a), y = words(b);
  if (!x.size || !y.size) return false;
  const shared = [...x].filter(w => y.has(w)).length;
  return shared / (x.size + y.size - shared) >= 0.5;
}
