import test from 'node:test';
import assert from 'node:assert/strict';
import { transcribeSpeech, hearSpeech, decodeWav, SPEECH, SPEECH_PROMPTS } from '../functions/shared/speech';

// A WAV with a pulsing square wave after the 44-byte header (silent when loud = false).
const wav = (bytes = 20000, loud = true) => {
  const pcm = Buffer.alloc(bytes);
  // Loud and quiet in turn every 100 ms, as speech is; one steady tone counts as noise.
  if (loud) for (let i = 0; i + 1 < bytes; i += 2) pcm.writeInt16LE(((i / 2) % 40 < 20 ? 1 : -1) * (Math.floor(i / 3200) % 2 ? 9000 : 1500), i);
  return Buffer.concat([Buffer.from('RIFF'), Buffer.alloc(4), Buffer.from('WAVE'), Buffer.alloc(32), pcm]).toString('base64');
};
const allow = async () => true;

test('a recording becomes clean text', async () => {
  assert.equal(await transcribeSpeech(wav(), { sub: 'u' }, async () => ' "I dey find iPhone 13 for Ikeja." ', allow), 'I dey find iPhone 13 for Ikeja.');
});

test('only real WAV recordings within the size limit are accepted', () => {
  assert.throws(() => decodeWav('not audio'), /INVALID_AUDIO/);
  assert.throws(() => decodeWav(Buffer.concat([Buffer.from('OggS'), Buffer.alloc(2000)]).toString('base64')), /INVALID_AUDIO/);
  assert.throws(() => decodeWav(wav(SPEECH.maxBytes + 10)), /INVALID_AUDIO/);
  assert.ok(decodeWav(wav()).length > 0);
});

test('limits apply per person, per IP for signed-out visitors, and in total', async () => {
  const model = async () => 'hello';
  await assert.rejects(transcribeSpeech(wav(), { sub: 'u' }, model, async name => name !== 'speechUser'), /TOO_MANY/);
  await assert.rejects(transcribeSpeech(wav(), { ip: '1.2.3.4' }, model, async name => name !== 'speechIp'), /TOO_MANY/);
  await assert.rejects(transcribeSpeech(wav(), {}, model, allow), /TOO_MANY/, 'signed out with no IP is refused');
  await assert.rejects(transcribeSpeech(wav(), { sub: 'u' }, model, async name => name !== 'speechAll'), /VOICE_UNAVAILABLE/);
  await assert.rejects(transcribeSpeech(wav(), { sub: 'u' }, async () => { throw new Error('x'); }, allow), /VOICE_UNAVAILABLE/);
});

test('silence never reaches the model, and model chatter is not treated as speech', async () => {
  let called = false;
  assert.equal(await transcribeSpeech(wav(20000, false), { sub: 'u' }, async () => { called = true; return 'The Basilica of the National Shrine'; }, allow), '');
  assert.equal(called, false);
  assert.equal(await transcribeSpeech(wav(), { sub: 'u' }, async () => '[none]', allow), '');
  assert.equal(await transcribeSpeech(wav(), { sub: 'u' }, async () => 'To find a generator you can:\n\n1. **Search online**', allow), '');
});

test('a transcript is sure when both wordings hear the same words, and a marked guess when they differ', async () => {
  const replies = (a: string, b: string) => async (_wav: Buffer, prompt: string) => prompt === SPEECH_PROMPTS[0] ? a : b;
  assert.equal(await transcribeSpeech(wav(), { sub: 'u' }, replies('iPhone 15', 'iPhone 15.'), allow), 'iPhone 15');
  assert.equal(await transcribeSpeech(wav(), { sub: 'u' }, replies('I am looking for a 50 kilogram bag of rice in Ikeja.', 'I am looking for a 50kg bag of rice in Ikeja.'), allow), 'I am looking for a 50 kilogram bag of rice in Ikeja.');
  // Background noise: each wording invents something different.
  assert.deepEqual(await hearSpeech(wav(), { sub: 'u' }, replies('iPhone 15', 'iPhone 15.'), allow), { text: 'iPhone 15', unsure: false });
  // The wordings disagree: the shorter one comes back for the person to check and edit.
  assert.deepEqual(await hearSpeech(wav(), { sub: 'u' }, replies('The first is the fact that the United States is a very large country.', 'The iPhone 15 is expected to be released in 2023.'), allow),
    { text: 'The iPhone 15 is expected to be released in 2023.', unsure: true });
  assert.deepEqual(await hearSpeech(wav(), { sub: 'u' }, replies('Tecno Spark 20', 'Techno spark twenty'), allow),
    { text: 'Tecno Spark 20', unsure: true });
  assert.deepEqual(await hearSpeech(wav(), { sub: 'u' }, replies('Laptop', '[none]'), allow), { text: 'Laptop', unsure: true });
  assert.deepEqual(await hearSpeech(wav(), { sub: 'u' }, replies('[none]', '[none]'), allow), { text: '', unsure: false });
});

test('one steady sound with no speech never reaches the model', async () => {
  const hum = Buffer.alloc(40000);
  for (let i = 0; i + 1 < hum.length; i += 2) hum.writeInt16LE(Math.round(3000 * Math.sin(i * Math.PI * 120 / 16000)), i);
  const clip = Buffer.concat([Buffer.from('RIFF'), Buffer.alloc(4), Buffer.from('WAVE'), Buffer.alloc(32), hum]).toString('base64');
  let called = false;
  assert.equal(await transcribeSpeech(clip, { sub: 'u' }, async () => { called = true; return 'The first is the fact'; }, allow), '');
  assert.equal(called, false);
});

test('live words while speaking: one call, their own limits, and never an error', async () => {
  const { previewSpeech } = await import('../functions/shared/speech');
  let calls = 0;
  const model = async (_w: Buffer, prompt: string) => { calls++; assert.equal(prompt, SPEECH_PROMPTS[0]); return ' "I need a wig" '; };
  assert.equal(await previewSpeech(wav(), { sub: 'u' }, model, allow), 'I need a wig');
  assert.equal(calls, 1, 'a preview is one transcription, not the two-wording check');
  const used: string[] = [];
  await previewSpeech(wav(), { sub: 'u' }, model, async name => { used.push(name); return true; });
  assert.deepEqual(used, ['speechPreviewUser', 'speechPreviewAll'], 'previews never use up the search allowance');
  assert.equal(await previewSpeech(wav(), { sub: 'u' }, model, async name => name !== 'speechPreviewUser'), '');
  assert.equal(await previewSpeech(wav(), { ip: '1.2.3.4' }, model, async name => name !== 'speechPreviewIp'), '');
  assert.equal(await previewSpeech(wav(), {}, model, allow), '', 'signed out with no IP');
  assert.equal(await previewSpeech(wav(), { sub: 'u' }, model, async name => name !== 'speechPreviewAll'), '');
  assert.equal(await previewSpeech(wav(20000, false), { sub: 'u' }, model, allow), '', 'silence');
  assert.equal(await previewSpeech('not audio', { sub: 'u' }, model, allow), '');
  assert.equal(await previewSpeech(wav(), { sub: 'u' }, async () => { throw new Error('down'); }, allow), '');
});
