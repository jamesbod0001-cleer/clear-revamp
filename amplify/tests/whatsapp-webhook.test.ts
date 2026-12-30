import { test, beforeEach, after } from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { WhatsAppSupportStore } from '../functions/shared/whatsapp-support-store';
import { handler } from '../functions/whatsapp-webhook/handler';
const originalInbound = WhatsAppSupportStore.prototype.inbound;
const originalDelivery = WhatsAppSupportStore.prototype.delivery;
let captured: any[] = [], fail = false;
const secret = 's'.repeat(32);
beforeEach(() => {
  process.env.WHATSAPP_WEBHOOK_ENABLED = 'true'; process.env.WHATSAPP_META_APP_SECRET = secret;
  process.env.WHATSAPP_WEBHOOK_VERIFY_TOKEN = secret; delete process.env.WHATSAPP_PROVIDER;
  process.env.WHATSAPP_BUSINESS_ACCOUNT_ID = '654321'; process.env.WHATSAPP_PHONE_NUMBER_ID = '123456';
  captured = []; fail = false;
  WhatsAppSupportStore.prototype.inbound = async m => { captured.push(m); if (fail) throw new Error('private details'); return { duplicate: false }; };
  WhatsAppSupportStore.prototype.delivery = async s => { captured.push(s); };
});
after(() => { WhatsAppSupportStore.prototype.inbound = originalInbound; WhatsAppSupportStore.prototype.delivery = originalDelivery; });
async function invoke(event: any) { return (handler as any)(event, {}); }
function post(payload: any, base64 = false) {
  const raw = JSON.stringify(payload);
  return { requestContext: { http: { method: 'POST' } }, headers: { 'X-Hub-Signature-256': 'sha256=' + createHmac('sha256', secret).update(raw).digest('hex') },
    body: base64 ? Buffer.from(raw).toString('base64') : raw, isBase64Encoded: base64 };
}
const payload = () => ({ object: 'whatsapp_business_account', entry: [{ id: '654321', changes: [{ field: 'messages', value: {
  messaging_product: 'whatsapp', metadata: { phone_number_id: '123456' }, messages: [{ id: 'wamid.test', from: '14695550123',
    timestamp: String(Math.floor(Date.now() / 1000)), type: 'text', text: { body: 'Need help' } }],
} }] }] });
test('webhook stays disabled by default and challenge requires exact token', async () => {
  const event = { requestContext: { http: { method: 'GET' } }, queryStringParameters: { 'hub.mode': 'subscribe', 'hub.challenge': '123', 'hub.verify_token': secret } };
  assert.equal((await invoke(event)).body, '123');
  process.env.WHATSAPP_WEBHOOK_ENABLED = 'false'; assert.equal((await invoke(event)).statusCode, 503);
  process.env.WHATSAPP_WEBHOOK_ENABLED = 'true'; event.queryStringParameters['hub.verify_token'] = 'wrong';
  assert.equal((await invoke(event)).statusCode, 403);
});
test('tampered webhook cannot write; signed base64 transport is decoded before verification', async () => {
  const bad = post(payload()); bad.body += ' ';
  assert.equal((await invoke(bad)).statusCode, 401); assert.equal(captured.length, 0);
  assert.equal((await invoke(post(payload(), true))).statusCode, 200); assert.equal(captured.length, 1);
});
test('persistence failure requests a Meta retry and never exposes the error contents', async () => {
  fail = true;
  const response = await invoke(post(payload()));
  assert.equal(response.statusCode, 503); assert.doesNotMatch(response.body, /private details/);
});
test('Termii webhook needs the URL token, has no Meta signature and stores the customer message', async () => {
  process.env.WHATSAPP_PROVIDER = 'termii'; process.env.WHATSAPP_BUSINESS_ACCOUNT_ID = 'termii';
  process.env.WHATSAPP_PHONE_NUMBER_ID = '01a232a3-99ac-7321-a8d9-dc67bee447f9';
  const body = JSON.stringify({ type: 'inbound', message_id: 'm1', receiver: process.env.WHATSAPP_PHONE_NUMBER_ID, sender: '2348021234567',
    message: 'Need help', received_at: new Date().toISOString(), channel: 'whatsapp' });
  const event = (token?: string) => ({ requestContext: { http: { method: 'POST' } }, headers: {}, body, isBase64Encoded: false,
    queryStringParameters: token ? { token } : undefined });
  assert.equal((await invoke(event())).statusCode, 401);
  assert.equal((await invoke(event('wrong'))).statusCode, 401);
  assert.equal(captured.length, 0);
  assert.equal((await invoke(event(secret))).statusCode, 200);
  assert.deepEqual(captured.map(m => [m.id, m.address, m.accountId, m.text]), [['termii:m1', '+2348021234567', 'termii', 'Need help']]);
});

// ---------- Termii's inbound trust (gap 5, WhatsApp) ----------
const DEVICE = '01a232a3-99ac-7321-a8d9-dc67bee447f9';
function termii(over: Record<string, string | undefined> = {}) {
  Object.assign(process.env, { WHATSAPP_PROVIDER: 'termii', WHATSAPP_BUSINESS_ACCOUNT_ID: 'termii', WHATSAPP_PHONE_NUMBER_ID: DEVICE });
  for (const k of ['WHATSAPP_TERMII_SIGNING_SECRET', 'WHATSAPP_TERMII_SOURCE_IPS', 'WHATSAPP_ASSISTANT_ENABLED', 'WHATSAPP_ASSISTANT_FUNCTION']) delete process.env[k];
  for (const [k, v] of Object.entries(over)) if (v === undefined) delete process.env[k]; else process.env[k] = v;
}
const termiiBody = (id = 'm1') => JSON.stringify({ type: 'inbound', message_id: id, receiver: DEVICE, sender: '2348021234567',
  message: 'Need help', received_at: new Date().toISOString(), channel: 'whatsapp' });
const termiiPost = (o: { token?: string; body?: string; headers?: Record<string, string>; ip?: string } = {}) => ({
  requestContext: { http: { method: 'POST', sourceIp: o.ip ?? '203.0.113.9' } }, headers: o.headers ?? {}, body: o.body ?? termiiBody(), isBase64Encoded: false,
  queryStringParameters: { token: o.token ?? secret } });

test('Termii: the URL token can be rotated, with the new and the previous token both accepted for a while', async () => {
  const next = 'n'.repeat(40);
  termii({ WHATSAPP_WEBHOOK_VERIFY_TOKEN: `${next},${secret}` });
  assert.equal((await invoke(termiiPost({ token: next }))).statusCode, 200);
  assert.equal((await invoke(termiiPost({ token: secret }))).statusCode, 200);
  assert.equal((await invoke(termiiPost({ token: 'x'.repeat(40) }))).statusCode, 401);
  termii({ WHATSAPP_WEBHOOK_VERIFY_TOKEN: `${next}, short` });
  assert.equal((await invoke(termiiPost({ token: 'short' }))).statusCode, 401, 'a short token in the list never counts');
  process.env.WHATSAPP_WEBHOOK_VERIFY_TOKEN = secret;
});

test('Termii: with a signing secret set, every post needs a valid X-Termii-Signature (HMAC-SHA512 of the body)', async () => {
  const key = 'k'.repeat(40);
  termii({ WHATSAPP_TERMII_SIGNING_SECRET: key });
  const body = termiiBody();
  const sig = createHmac('sha512', key).update(body).digest('hex');
  assert.equal((await invoke(termiiPost({ body }))).statusCode, 401, 'no signature');
  assert.equal((await invoke(termiiPost({ body, headers: { 'X-Termii-Signature': createHmac('sha512', 'wrong').update(body).digest('hex') } }))).statusCode, 401);
  assert.equal((await invoke(termiiPost({ body: body.replace('Need help', 'Send money'), headers: { 'x-termii-signature': sig } }))).statusCode, 401, 'a changed body');
  assert.equal(captured.length, 0);
  assert.equal((await invoke(termiiPost({ body, headers: { 'x-termii-signature': sig } }))).statusCode, 200);
  assert.equal((await invoke(termiiPost({ body, token: 'x'.repeat(40), headers: { 'x-termii-signature': sig } }))).statusCode, 401, 'the URL token is still needed');
  assert.equal(captured.length, 1);
});

test('Termii: with source addresses set, posts from anywhere else are refused', async () => {
  termii({ WHATSAPP_TERMII_SOURCE_IPS: '198.51.100.7, 203.0.113.0/24' });
  assert.equal((await invoke(termiiPost({ ip: '192.0.2.1' }))).statusCode, 403);
  assert.equal((await invoke(termiiPost({ ip: '203.0.114.1' }))).statusCode, 403);
  assert.equal(captured.length, 0);
  assert.equal((await invoke(termiiPost({ ip: '203.0.113.200' }))).statusCode, 200);
  assert.equal((await invoke(termiiPost({ ip: '198.51.100.7' }))).statusCode, 200);
});

test('a message already stored is never answered again, except as the provider’s own prompt retry', async () => {
  const { LambdaClient } = await import('@aws-sdk/client-lambda');
  const invoked: any[] = [];
  const original = LambdaClient.prototype.send;
  (LambdaClient.prototype as any).send = async (c: any) => { invoked.push(JSON.parse(Buffer.from(c.input.Payload).toString('utf8'))); return {}; };
  try {
    termii({ WHATSAPP_ASSISTANT_ENABLED: 'true', WHATSAPP_ASSISTANT_FUNCTION: 'assistant-fn' });
    let seen: any = { duplicate: false };
    WhatsAppSupportStore.prototype.inbound = async () => seen;
    assert.equal((await invoke(termiiPost())).statusCode, 200);
    assert.equal(invoked.length, 1, 'a new message is answered');
    seen = { duplicate: true, storedAt: new Date(Date.now() - 60_000).toISOString() };
    assert.equal((await invoke(termiiPost())).statusCode, 200);
    assert.equal(invoked.length, 2, 'a retry a minute later still reaches the assistant (it claims each message once)');
    seen = { duplicate: true, storedAt: new Date(Date.now() - 3 * 86_400_000).toISOString() };
    assert.equal((await invoke(termiiPost())).statusCode, 200);
    assert.equal(invoked.length, 2, 'a replay of an old message is never acted on again');
  } finally { (LambdaClient.prototype as any).send = original; }
});
