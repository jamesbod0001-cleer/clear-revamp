import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Deal chat's call button: Cleer rings the caller, then connects them to the other person on the deal. Neither sees the
// other's number, and the call is recorded. Only where the voice provider can connect two calls (Africa's Talking).

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: gateway } = await import('../functions/rider-gateway/handler');
const { handler: delivery } = await import('../functions/delivery-action/handler');

const buyerPhone = '+2348030000777', sellerPhone = '+2348030000888', cleerNumber = '+2347000000001';
const act = async (action: string, sub = 'buyer') => JSON.parse(await delivery({ identity: { sub }, arguments: { agreementId: 'a', action, payload: '{}' } } as any, {} as any, () => {}) as any);
const at = async (fields: Record<string, string>) => {
  const r: any = await gateway({ requestContext: { http: { method: 'POST' }, domainName: 'rider.example.test' }, rawPath: '/', rawQueryString: 'secret=s3cret',
    queryStringParameters: { secret: 's3cret' }, headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams(fields).toString(), isBase64Encoded: false } as any, {} as any, () => {});
  return String(r.body);
};

const atEnv = { MESSAGING_PROVIDER: 'termii', TERMII_SMS_ENABLED: 'true', TERMII_SMS_BASE_URL: 'https://v4.api.termii.com', TERMII_API_KEY: 'termii-key',
  MESSAGING_VOICE_PROVIDER: 'africastalking', MESSAGING_USERNAME: 'cleer', MESSAGING_API_KEY: 'at-key', MESSAGING_VOICE_NUMBER: cleerNumber, MESSAGING_INBOUND_SECRET: 's3cret' };

async function withVoice(run: (posts: { url: string; body: string }[]) => Promise<void>, env: Record<string, string> = atEnv) {
  const keep = { ...process.env }, realFetch = globalThis.fetch;
  Object.assign(process.env, env);
  const posts: { url: string; body: string }[] = [];
  globalThis.fetch = (async (url: any, o: any) => {
    posts.push({ url: String(url), body: String(o?.body) });
    return Response.json({ entries: [{ status: 'Queued', sessionId: 'ATVId_9' }], errorMessage: 'None' });
  }) as typeof fetch;
  try { await run(posts); } finally {
    globalThis.fetch = realFetch;
    for (const k of Object.keys(process.env)) if (!(k in keep)) delete process.env[k];
    Object.assign(process.env, keep);
  }
}

beforeEach(() => {
  db.tables.clear();
  db.seed('Agreement', { id: 'a', status: 'FUNDED', acceptedAt: '2026-12-01T10:00:00.000Z', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], amount: 10000, currency: 'NGN', description: 'Shoes' });
  db.seed('User', { id: 'buyer', firstName: 'Tunde', phoneNumber: buyerPhone, isPhoneVerified: true });
  db.seed('User', { id: 'seller', firstName: 'Ada', phoneNumber: sellerPhone, isPhoneVerified: true });
});

test('the buyer is rung from Cleer’s number and, on answering, connected to the seller with the call recorded', async () => {
  await withVoice(async posts => {
    assert.deepEqual(await act('callCheck'), { available: true });
    assert.deepEqual(await act('callOther'), { calling: true });
    const calls = posts.filter(p => p.url.includes('voice.africastalking.com/call'));
    assert.equal(calls.length, 1);
    assert.equal(new URLSearchParams(calls[0].body).get('to'), buyerPhone, 'Cleer rings the caller, not the seller');
    assert.equal(new URLSearchParams(calls[0].body).get('from'), cleerNumber);
    // A second tap while it is ringing doesn't ring again.
    await act('callOther');
    assert.equal(posts.filter(p => p.url.includes('voice.africastalking.com/call')).length, 1);
    // Nothing the app receives carries either number.
    assert.doesNotMatch(JSON.stringify(await act('callCheck')), /803/);
    const answered = await at({ sessionId: 'ATVId_9', isActive: '1', direction: 'Outbound', callerNumber: cleerNumber, destinationNumber: buyerPhone });
    assert.match(answered, /<Say>This is Cleer\. Connecting you to the other person on your deal\. This call is recorded\.<\/Say>/);
    assert.match(answered, new RegExp(`<Dial phoneNumbers="\\${sellerPhone}" record="true" sequential="true" callerId="\\${cleerNumber}"/>`));
    // Read once: the end-of-call notice doesn't connect anyone again.
    assert.doesNotMatch(await at({ sessionId: 'ATVId_9', isActive: '0', direction: 'Outbound', destinationNumber: buyerPhone }), /<Dial/);
  });
});

test('the seller can call the buyer the same way', async () => {
  await withVoice(async posts => {
    await act('callOther', 'seller');
    assert.equal(new URLSearchParams(posts.find(p => p.url.includes('/call'))!.body).get('to'), sellerPhone);
    assert.match(await at({ sessionId: 'x', isActive: '1', direction: 'Outbound', destinationNumber: sellerPhone }), new RegExp(`phoneNumbers="\\${buyerPhone}"`));
  });
});

test('off where calls can’t be connected: Termii alone or the mock say no, and nothing is rung', async () => {
  await withVoice(async posts => {
    assert.deepEqual(await act('callCheck'), { available: false });
    await assert.rejects(act('callOther'), /CALLS_UNAVAILABLE/);
    assert.equal(posts.filter(p => p.url.includes('/call')).length, 0);
  }, { MESSAGING_PROVIDER: 'termii', TERMII_SMS_ENABLED: 'true', TERMII_API_KEY: 'k', MESSAGING_INBOUND_SECRET: 's3cret' });
  await withVoice(async () => {
    assert.deepEqual(await act('callCheck'), { available: false });
  }, { MESSAGING_PROVIDER: 'mock' });
});

test('no call before the deal is accepted, after it ends, between blocked people, or to a number not verified', async () => {
  await withVoice(async posts => {
    db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'AWAITING_RECIPIENT', acceptedAt: null });
    assert.deepEqual(await act('callCheck'), { available: false });
    await assert.rejects(act('callOther'), /CALL_CLOSED/);
    db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'RELEASED', acceptedAt: '2026-12-01T10:00:00.000Z' });
    await assert.rejects(act('callOther'), /CALL_CLOSED/);
    db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'IN_PROGRESS' });
    db.seed('UserBlock', { id: 'seller_buyer', blockerId: 'seller', blockedId: 'buyer' });
    await assert.rejects(act('callOther'), /BLOCKED/);
    db.table('UserBlock').clear();
    db.seed('User', { id: 'seller', firstName: 'Ada', phoneNumber: sellerPhone, isPhoneVerified: false });
    await assert.rejects(act('callOther'), /OTHER_NO_PHONE/);
    assert.equal(posts.filter(p => p.url.includes('/call')).length, 0);
    await assert.rejects(act('callOther', 'stranger'), /NOT_FOUND/);
  });
});

test('a call the provider refuses leaves nothing waiting, so the next answered call isn’t connected', async () => {
  await withVoice(async () => {
    const realFetch = globalThis.fetch;
    globalThis.fetch = (async () => Response.json({ entries: [{ status: 'InvalidPhoneNumber' }], errorMessage: 'None' })) as typeof fetch;
    try { await assert.rejects(act('callOther'), /CALL_FAILED/); } finally { globalThis.fetch = realFetch; }
    assert.doesNotMatch(await at({ sessionId: 'y', isActive: '1', direction: 'Outbound', destinationNumber: buyerPhone }), /<Dial/);
  });
});
