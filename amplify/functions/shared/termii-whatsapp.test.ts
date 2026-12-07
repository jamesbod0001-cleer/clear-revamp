import assert from 'node:assert/strict';
import test from 'node:test';
import { parseTermiiEvents, sendTermiiWhatsAppOtp, sendTermiiWhatsAppSupport, termiiWebhookAllowed } from './termii-whatsapp';
import { sendWhatsAppSupport, whatsappOtpReady, whatsappSender } from './whatsapp-provider';

const device = '01a232a3-99ac-7321-a8d9-dc67bee447f9';
const env = { WHATSAPP_PROVIDER: 'termii', WHATSAPP_TERMII_BASE_URL: 'https://v4.api.termii.com', WHATSAPP_API_KEY: 'termii-key',
  WHATSAPP_PHONE_NUMBER_ID: device, WHATSAPP_SUPPORT_ENABLED: 'true', WHATSAPP_OTP_ENABLED: 'true', WHATSAPP_OTP_TEMPLATE: '1493-csdn3-ns34w-sd3434-dfdf' };
const ok = (id = '3017516375426287994947985') => Response.json({ code: 'ok', balance: 10, message_id: id, message: 'Successfully Sent', message_id_str: id });

test('Termii sends a support reply from Cleer\'s device to the customer, without a plus sign', async () => {
  let call: any;
  const result = await sendWhatsAppSupport('+2348021234567', 'Hello from Cleer', `waout_${'a'.repeat(64)}`, env, async (url, options) => {
    call = { url, body: JSON.parse(String(options?.body)), redirect: options?.redirect };
    return ok('sig_10f4');
  });
  assert.equal(call.url, 'https://v4.api.termii.com/api/whatsapp/freeform');
  assert.equal(call.redirect, 'error');
  assert.deepEqual(call.body, { api_key: 'termii-key', device_id: device, phone_number: '2348021234567', content: 'Hello from Cleer', preview_url: false });
  assert.deepEqual(result, { messageId: 'termii:sig_10f4' });
  assert.equal(whatsappSender(env), device);
});

test('Termii login codes use the approved template and only an "otp" value', async () => {
  let body: any;
  await sendTermiiWhatsAppOtp('+447700900123', '012345', env, async (url, options) => {
    assert.equal(url, 'https://v4.api.termii.com/api/send/template');
    body = JSON.parse(String(options?.body)); return ok();
  });
  assert.deepEqual(body, { api_key: 'termii-key', device_id: device, template_id: env.WHATSAPP_OTP_TEMPLATE, phone_number: '447700900123', data: { otp: '012345' } });
  assert.equal(whatsappOtpReady(env), true);
  // Meta's default template name is not a Termii template ID, so the WhatsApp option stays off until one is set.
  assert.equal(whatsappOtpReady({ ...env, WHATSAPP_OTP_TEMPLATE: 'cleer_otp' }), false);
  assert.equal(whatsappOtpReady({ ...env, WHATSAPP_OTP_ENABLED: 'false' }), false);
});

test('Termii is never sent the key outside termii.com, and an unclear answer is not called accepted', async () => {
  const never = async () => assert.fail('must not call');
  for (const base of ['http://v4.api.termii.com', 'https://termii.com.evil.example', 'https://v4.api.termii.com/x', 'https://evil.example']) {
    await assert.rejects(sendTermiiWhatsAppSupport('+2348021234567', 'Hi', '', { ...env, WHATSAPP_TERMII_BASE_URL: base }, never as any), /WHATSAPP_NOT_READY/);
  }
  await assert.rejects(sendTermiiWhatsAppSupport('+2348021234567', 'Hi', '', env, async () => Response.json({ code: 'error', message: 'Device offline' })), /UNCONFIRMED/);
  await assert.rejects(sendTermiiWhatsAppSupport('+2348021234567', 'Hi', '', env, async () => { throw new Error('timeout'); }), /UNCONFIRMED/);
  await assert.rejects(sendTermiiWhatsAppSupport('+2348021234567', 'Hi', '', { ...env, WHATSAPP_SUPPORT_ENABLED: 'false' }, never as any), /NOT_READY/);
});

test('Termii webhook needs the private token and keeps only WhatsApp messages to Cleer\'s device', () => {
  const token = 'x'.repeat(40);
  assert.equal(termiiWebhookAllowed(token, token), true);
  assert.equal(termiiWebhookAllowed('y'.repeat(40), token), false);
  assert.equal(termiiWebhookAllowed(undefined, token), false);
  assert.equal(termiiWebhookAllowed('short', 'short'), false);
  const now = Date.parse('2026-12-01T12:00:00Z');
  const base = { type: 'inbound', id: 'a1', message_id: 'm1', receiver: device, sender: '2348021234567', message: 'Send funds', received_at: '2026-12-01 12:30:00', cost: null, channel: 'whatsapp' };
  const { messages, statuses } = parseTermiiEvents([
    base,
    { ...base, message_id: 'm2', sender: '08031234567', channel: null, received_at: '2026-12-01T10:00:00Z' },
    { ...base, message_id: 'm3', receiver: 'Cleer', channel: 'generic' },
    { ...base, message_id: 'm4', type: 'outbound', status: 'Delivered' },
    { ...base, message_id: 'm5', sender: 'abc' },
  ], 'termii', device, now);
  assert.deepEqual(statuses, []);
  assert.deepEqual(messages.map(m => [m.id, m.address, m.at, m.text]), [
    ['termii:m1', '+2348021234567', '2026-12-01T11:30:00.000Z', 'Send funds'],
    ['termii:m2', '+2348031234567', '2026-12-01T10:00:00.000Z', 'Send funds'],
  ]);
  assert.equal(messages[0].phoneId, device);
});

test('Termii\'s camelCase WhatsApp events are read: from or waId, messageId, receivedAt and senderName', () => {
  const now = Date.parse('2026-12-01T19:44:10Z');
  const event = { senderName: 'Ada', channel: 'whatsapp', messageId: 'wamid.abc', messageType: 'text', type: 'inbound', waId: '2348021234567',
    businessAccountId: '123', contextMessageId: null, mimeType: null, mediaId: null, to: '2348140779765', from: '2348021234567',
    receivedAt: '2026-12-01T19:44:06Z', message: 'send funds', mediaUrl: null };
  const [m] = parseTermiiEvents(event, 'termii', device, now).messages;
  assert.deepEqual([m.id, m.address, m.name, m.text, m.at], ['termii:wamid.abc', '+2348021234567', 'Ada', 'send funds', '2026-12-01T19:44:06.000Z']);
  const epoch = parseTermiiEvents({ ...event, waId: undefined, receivedAt: 1796154246000 }, 'termii', device, now).messages[0];
  assert.deepEqual([epoch.address, epoch.at], ['+2348021234567', '2026-12-01T19:44:06.000Z']);
});
