import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { paymentWebhookConfig, routePaymentWebhook } from './payment-webhook-routing';
const raw = JSON.stringify({ type: 'charge.completed', data: { reference: 'synthetic-no-money' } });
const signature = createHmac('sha256', 'test-secret').update(raw).digest('base64');
const event = { body: raw, headers: { 'Flutterwave-Signature': signature } };
const config = { secret: 'test-secret', mainUrl: 'https://main.lambda-url.eu-west-1.on.aws/', testingUrl: 'https://testing.lambda-url.eu-west-1.on.aws/' };
test('testing ignores a saved main destination unless shared routing is explicitly enabled', async () => {
  const source = { FLW_SECRET_HASH: config.secret, MAIN_WEBHOOK_URL: config.mainUrl, TESTING_WEBHOOK_URL: config.testingUrl };
  for (const enabled of [undefined, 'false']) {
    const calls: string[] = [];
    const result = await routePaymentWebhook(event, paymentWebhookConfig({ ...source, FLW_SHARED_WEBHOOK_ENABLED: enabled }), (async url => {
      calls.push(String(url)); return new Response('', { status: 200 });
    }) as typeof fetch);
    assert.equal(result.statusCode, 200);
    assert.deepEqual(calls, [config.testingUrl]);
  }
  assert.equal(paymentWebhookConfig({ ...source, FLW_SHARED_WEBHOOK_ENABLED: 'true' }).mainUrl, config.mainUrl);
});
test('one signed webhook reaches both existing backends with the exact raw body and signature', async () => {
  const requests: any[] = [];
  const result = await routePaymentWebhook(event, config, (async (url, options) => { requests.push({ url, options }); return new Response('', { status: 200 }); }) as typeof fetch);
  assert.equal(result.statusCode, 200); assert.equal(requests.length, 2);
  for (const { options } of requests) { assert.equal(options.body, raw); assert.equal(options.headers['flutterwave-signature'], signature); assert.equal(options.redirect, 'error'); }
});
test('unsigned or modified payloads never reach either backend', async () => {
  let calls = 0; const send = (async () => { calls++; return new Response(''); }) as typeof fetch;
  assert.equal((await routePaymentWebhook({ ...event, body: raw + ' ' }, config, send)).statusCode, 401);
  assert.equal((await routePaymentWebhook({ ...event, headers: {} }, config, send)).statusCode, 401);
  assert.equal(calls, 0);
});
test('a destination failure asks the provider to retry instead of silently losing testing or main updates', async () => {
  const result = await routePaymentWebhook(event, config, (async url => new Response('', { status: String(url).includes('testing.') ? 500 : 200 })) as typeof fetch);
  assert.equal(result.statusCode, 503);
});
test('base64 transport preserves the signed payload, and arbitrary destinations are refused', async () => {
  const encoded = { ...event, body: Buffer.from(raw).toString('base64'), isBase64Encoded: true };
  let calls = 0;
  const send = (async (_url, options) => { calls++; assert.equal(options?.body, raw); return new Response(''); }) as typeof fetch;
  assert.equal((await routePaymentWebhook(encoded, config, send)).statusCode, 200);
  assert.equal((await routePaymentWebhook(event, { ...config, mainUrl: 'https://example.com/' }, send)).statusCode, 503);
  assert.equal(calls, 2);
});
