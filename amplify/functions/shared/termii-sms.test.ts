import assert from 'node:assert/strict';
import test from 'node:test';
import { sendTermiiSms, termiiSmsReady } from './termii-sms';

const env = { TERMII_SMS_ENABLED: 'true', TERMII_SMS_BASE_URL: 'https://v4.api.termii.com', TERMII_API_KEY: 'termii-key', TERMII_SMS_SENDER_ID: 'Cleer' };

test('only Nigerian numbers go to Termii, and only when it is switched on', () => {
  assert.equal(termiiSmsReady('+2348021234567', env), true);
  assert.equal(termiiSmsReady('+447700900123', env), false);
  assert.equal(termiiSmsReady('+14695550123', env), false);
  assert.equal(termiiSmsReady('+2348021234567', { ...env, TERMII_SMS_ENABLED: 'false' }), false);
});

test('a code goes through the DND route from the Cleer sender, without a plus sign', async () => {
  let call: any;
  const result = await sendTermiiSms('+2348021234567', 'Cleer: Your code is 123456.', env, async (url, options) => {
    call = { url, body: JSON.parse(String(options?.body)), redirect: options?.redirect };
    return Response.json({ code: 'ok', message_id: '9122821270554876574', message: 'Successfully Sent', balance: 9, user: 'Cleer' });
  });
  assert.equal(call.url, 'https://v4.api.termii.com/api/sms/send');
  assert.equal(call.redirect, 'error');
  assert.deepEqual(call.body, { api_key: 'termii-key', to: '2348021234567', from: 'Cleer', sms: 'Cleer: Your code is 123456.', type: 'plain', channel: 'dnd' });
  assert.deepEqual(result, { messageId: '9122821270554876574' });
});

test('Termii errors are thrown so AWS can send the code instead, and the key never leaves termii.com', async () => {
  await assert.rejects(sendTermiiSms('+2348021234567', 'hi', env, async () => new Response('', { status: 400 })), /REJECTED_400/);
  await assert.rejects(sendTermiiSms('+2348021234567', 'hi', env, async () => Response.json({ code: 'error', message: 'Insufficient balance' })), /UNCONFIRMED/);
  const never = async () => assert.fail('must not call');
  for (const base of ['https://evil.example', 'https://termii.com.evil.example', 'http://v4.api.termii.com']) {
    await assert.rejects(sendTermiiSms('+2348021234567', 'hi', { ...env, TERMII_SMS_BASE_URL: base }, never as any), /NOT_READY/);
  }
});
