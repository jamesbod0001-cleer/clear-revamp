import { test } from 'node:test';
import assert from 'node:assert/strict';
import { metaWhatsAppConfig, sendMetaWhatsAppOtp } from './meta-whatsapp';
const config = { WHATSAPP_OTP_ENABLED: 'true', WHATSAPP_OTP_URL: 'https://graph.facebook.com/v27.0/123/messages',
  WHATSAPP_API_KEY: 'test-token', WHATSAPP_OTP_TEMPLATE: 'cleer_otp', WHATSAPP_OTP_LANGUAGE: 'en_US' };
test('Meta OTP preserves exact approved locale, country code and matching copy-button code', async () => {
  let calls = 0;
  const request = (async (url, init) => {
    calls++;
    assert.equal(url, config.WHATSAPP_OTP_URL);
    assert.equal(init?.redirect, 'error');
    const p = JSON.parse(String(init?.body));
    assert.equal(p.to, '14695550123'); assert.equal(p.template.language.code, 'en_US');
    assert.equal(p.template.components[0].parameters[0].text, '123456');
    assert.equal(p.template.components[1].parameters[0].text, '123456');
    return Response.json({ messaging_product: 'whatsapp', messages: [{ id: 'wamid.test' }] });
  }) as typeof fetch;
  assert.equal((await sendMetaWhatsAppOtp('+14695550123', '123456', config, request)).messageId, 'wamid.test');
  assert.equal(calls, 1);
});
test('WhatsApp setup rejects unsafe endpoints and cannot bypass the enable flag', async () => {
  for (const url of ['https://evil.example/v27.0/123/messages', 'http://graph.facebook.com/v27.0/123/messages',
    'https://graph.facebook.com/v27.0/123/messages?token=x', 'https://graph.facebook.com:444/v27.0/123/messages',
    'https://user:pass@graph.facebook.com/v27.0/123/messages']) {
    assert.throws(() => metaWhatsAppConfig({ ...config, WHATSAPP_OTP_URL: url }), /WHATSAPP_NOT_READY/);
  }
  const never = (async () => { assert.fail('must not send'); }) as typeof fetch;
  await assert.rejects(sendMetaWhatsAppOtp('+14695550123', '123456', { ...config, WHATSAPP_OTP_ENABLED: 'false' }, never), /NOT_READY/);
  await assert.rejects(sendMetaWhatsAppOtp('4695550123', '123456', config, never), /INVALID/);
  await assert.rejects(sendMetaWhatsAppOtp('+14695550123', 'bad-code', config, never), /INVALID/);
});
test('Meta rejection, malformed success and ambiguous timeout never claim delivery or leak provider response', async () => {
  for (const response of [Response.json({ secret: 'sensitive-response' }, { status: 401 }),
    Response.json({ messaging_product: 'whatsapp', messages: [] }),
    Response.json({ error: { message: 'sensitive-response' }, messages: [{ id: 'wamid.test' }] })]) {
    await assert.rejects(sendMetaWhatsAppOtp('+14695550123', '123456', config, (async () => response) as typeof fetch),
      e => /WHATSAPP_DELIVERY_/.test(String(e)) && !String(e).includes('sensitive-response'));
  }
  let calls = 0;
  await assert.rejects(sendMetaWhatsAppOtp('+14695550123', '123456', config, (async () => {
    calls++; throw new Error('test-token');
  }) as typeof fetch), /WHATSAPP_DELIVERY_UNCONFIRMED/);
  assert.equal(calls, 1);
});
