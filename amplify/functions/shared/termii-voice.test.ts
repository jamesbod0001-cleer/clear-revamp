import assert from 'node:assert/strict';
import test from 'node:test';
import { sendTermiiVoiceOtp, voiceOtpEnabled, voiceOtpReady } from './termii-voice';

const env = { VOICE_OTP_ENABLED: 'true', TERMII_SMS_BASE_URL: 'https://v4.api.termii.com', TERMII_API_KEY: 'termii-key' };
const accepted = () => Response.json({ code: 'ok', balance: 788.57, message_id: '3017545719517588296261695', pinId: '3017545719517588296261695', message: 'Successfully Sent' });

test('a call is offered only where it is switched on, and only to Nigerian mobile numbers', () => {
  assert.equal(voiceOtpEnabled(env), true);
  assert.equal(voiceOtpEnabled({}), false);
  assert.equal(voiceOtpReady('+2348021234567', env), true);
  assert.equal(voiceOtpReady('+447700900123', env), false);
  assert.equal(voiceOtpReady('+2348021234567', { ...env, VOICE_OTP_ENABLED: 'false' }), false);
});

test('the code is handed to the voice call endpoint for the same number, without a plus sign', async () => {
  let call: any;
  const result = await sendTermiiVoiceOtp('+2348021234567', '482913', env, async (url, options) => {
    call = { url, method: options?.method, body: JSON.parse(String(options?.body)), redirect: options?.redirect };
    return accepted();
  });
  assert.equal(call.url, 'https://v4.api.termii.com/api/sms/otp/call');
  assert.equal(call.method, 'POST');
  assert.equal(call.redirect, 'error');
  assert.deepEqual(call.body, { api_key: 'termii-key', phone_number: '2348021234567', code: 482913 });
  assert.deepEqual(result, { callId: '3017545719517588296261695' });
});

test('a code that starts with zero keeps its zero', async () => {
  let body: any;
  await sendTermiiVoiceOtp('+2348021234567', '048291', env, async (_url, options) => { body = JSON.parse(String(options?.body)); return accepted(); });
  assert.equal(body.code, '048291');
});

test('nothing is called for a wrong number, a wrong code or a deployment that is not set up', async () => {
  const never = async () => assert.fail('must not call');
  await assert.rejects(sendTermiiVoiceOtp('+447700900123', '482913', env, never), /VOICE_OTP_INVALID/);
  await assert.rejects(sendTermiiVoiceOtp('+2348021234567', '48', env, never), /VOICE_OTP_INVALID/);
  await assert.rejects(sendTermiiVoiceOtp('+2348021234567', '48291a', env, never), /VOICE_OTP_INVALID/);
  await assert.rejects(sendTermiiVoiceOtp('+2348021234567', '482913', { ...env, VOICE_OTP_ENABLED: 'false' }, never), /VOICE_OTP_INVALID/);
  await assert.rejects(sendTermiiVoiceOtp('+2348021234567', '482913', { ...env, TERMII_API_KEY: '' }, never), /VOICE_OTP_NOT_READY/);
  for (const base of ['https://evil.example', 'https://termii.com.evil.example', 'http://v4.api.termii.com', '']) {
    await assert.rejects(sendTermiiVoiceOtp('+2348021234567', '482913', { ...env, TERMII_SMS_BASE_URL: base }, never), /VOICE_OTP_NOT_READY/);
  }
});

test('a refusal or an unclear answer is an error, never a silent success', async () => {
  await assert.rejects(sendTermiiVoiceOtp('+2348021234567', '482913', env, async () => new Response('', { status: 401 })), /REJECTED_401/);
  await assert.rejects(sendTermiiVoiceOtp('+2348021234567', '482913', env, async () => Response.json({ code: 'error', message: 'Insufficient balance' })), /UNCONFIRMED/);
  await assert.rejects(sendTermiiVoiceOtp('+2348021234567', '482913', env, async () => new Response('not json')), /UNCONFIRMED/);
  await assert.rejects(sendTermiiVoiceOtp('+2348021234567', '482913', env, async () => { throw new Error('timeout'); }), /UNCONFIRMED/);
});
