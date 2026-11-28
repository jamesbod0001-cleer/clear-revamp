import test from 'node:test';
import assert from 'node:assert/strict';
import { transcribeSpeech, decodeWav, SPEECH } from '../functions/shared/speech';

// A WAV with a loud square wave after the 44-byte header (silent when loud = false).
const wav = (bytes = 20000, loud = true) => {
  const pcm = Buffer.alloc(bytes);
  if (loud) for (let i = 0; i + 1 < bytes; i += 2) pcm.writeInt16LE((i / 2) % 40 < 20 ? 9000 : -9000, i);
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
