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
  WhatsAppSupportStore.prototype.inbound = async m => { captured.push(m); if (fail) throw new Error('private details'); };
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
