import test from 'node:test';
import assert from 'node:assert/strict';
import { AVA_VOICE, avaSsml, avaVoice, forgetAvaVoice, sayable, voiceConfig } from './ava-voice';

const env = { AZURE_SPEECH_KEY: 'k'.repeat(32), AZURE_SPEECH_REGION: 'westeurope' };
const mp3 = Uint8Array.from([0x49, 0x44, 0x33, 1, 2, 3]);

function fakeAzure(reply: { ok?: boolean; status?: number; wait?: number } = {}) {
  const calls: { url: string; headers: Record<string, string>; body: string }[] = [];
  const fetchFn = async (url: string, init: { headers: Record<string, string>; body: string; signal: AbortSignal }) => {
    calls.push({ url, headers: init.headers, body: init.body });
    if (reply.wait) await new Promise((done, stop) => {
      const t = setTimeout(done, reply.wait);
      init.signal.addEventListener('abort', () => { clearTimeout(t); stop(Object.assign(new Error('timed out'), { name: 'TimeoutError' })); });
    });
    return { ok: reply.ok ?? true, status: reply.status ?? 200, arrayBuffer: async () => mp3.buffer.slice(0) as ArrayBuffer };
  };
  return { calls, fetchFn };
}

test('Ava’s voice stays off until a real key and a region are set, so the phone speaks instead', async () => {
  forgetAvaVoice();
  assert.equal(voiceConfig({}), null);
  assert.equal(voiceConfig({ AZURE_SPEECH_KEY: 'none', AZURE_SPEECH_REGION: 'westeurope' }), null, 'a placeholder secret keeps it off');
  assert.equal(voiceConfig({ ...env, AZURE_SPEECH_REGION: '' }), null);
  assert.equal(voiceConfig({ ...env, AZURE_SPEECH_REGION: 'evil.example.com/x' }), null, 'the region is only ever a plain name');
  assert.deepEqual(voiceConfig(env), { key: env.AZURE_SPEECH_KEY, region: 'westeurope', voice: 'en-NG-EzinneNeural' });
  assert.equal(voiceConfig({ ...env, AVA_VOICE_NAME: 'en-NG-AbeoNeural' })?.voice, 'en-NG-AbeoNeural', 'the voice is a setting');
  const { calls, fetchFn } = fakeAzure();
  assert.equal(await avaVoice('Which area should I check?', { env: {}, fetchFn }), null);
  assert.equal(calls.length, 0);
});

test('Ava asks Azure for Ezinne in Nigerian English and gets MP3 back, once per line', async () => {
  forgetAvaVoice();
  const { calls, fetchFn } = fakeAzure();
  const audio = await avaVoice('  Tokunbo   or new? ', { env, fetchFn });
  assert.equal(audio, Buffer.from(mp3).toString('base64'));
  assert.equal(calls[0].url, 'https://westeurope.tts.speech.microsoft.com/cognitiveservices/v1');
  assert.equal(calls[0].headers['Ocp-Apim-Subscription-Key'], env.AZURE_SPEECH_KEY);
  assert.equal(calls[0].headers['X-Microsoft-OutputFormat'], AVA_VOICE.format);
  assert.equal(calls[0].body, '<speak version="1.0" xml:lang="en-NG"><voice name="en-NG-EzinneNeural">Tokunbo or new?</voice></speak>');
  assert.equal(await avaVoice('Tokunbo or new?', { env, fetchFn }), audio);
  assert.equal(calls.length, 1, 'a line Ava says again comes from memory');
});

test('words that look like markup are read out as words', () => {
  assert.equal(avaSsml('Tom & Jerry <toys>', 'en-NG-EzinneNeural'),
    '<speak version="1.0" xml:lang="en-NG"><voice name="en-NG-EzinneNeural">Tom &amp; Jerry &lt;toys&gt;</voice></speak>');
});

test('a refusal, a slow answer or a long line gives null, so the app uses the phone’s voice', async () => {
  forgetAvaVoice();
  assert.equal(await avaVoice('Which area?', { env, fetchFn: fakeAzure({ ok: false, status: 401 }).fetchFn }), null);
  assert.equal(await avaVoice('Which area?', { env, fetchFn: fakeAzure({ wait: 200 }).fetchFn, timeoutMs: 20 }), null);
  const { calls, fetchFn } = fakeAzure();
  assert.equal(await avaVoice('a'.repeat(AVA_VOICE.maxChars + 1), { env, fetchFn }), null);
  assert.equal(calls.length, 0);
});

test('the app can only ask Ava to say short, plain lines', () => {
  assert.equal(sayable('Hi, I’m Ava. What are you looking for?'), 'Hi, I’m Ava. What are you looking for?');
  assert.equal(sayable('It’s at 2 shops. Ade has it for 250,000 naira.'), 'It’s at 2 shops. Ade has it for 250,000 naira.');
  for (const bad of ['', 'x', 'a'.repeat(AVA_VOICE.maxChars + 1), 'Go to https://x.co', 'Mail me at a@b.co', 'Call 08012345678', '<speak>', 42, null])
    assert.equal(sayable(bad), null, String(bad));
});
