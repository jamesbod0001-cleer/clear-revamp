import { test } from 'node:test';
import assert from 'node:assert/strict';
import { getMessaging } from './providers/messaging-provider';
import { getIdentityProvider } from './providers/identity-provider';

const withEnv = async (values: Record<string, string | undefined>, run: () => Promise<void>) => {
  const before = Object.fromEntries(Object.keys(values).map(k => [k, process.env[k]]));
  for (const [k, v] of Object.entries(values)) { if (v === undefined) delete process.env[k]; else process.env[k] = v; }
  try { await run(); } finally {
    for (const [k, v] of Object.entries(before)) { if (v === undefined) delete process.env[k]; else process.env[k] = v; }
  }
};

test('a mistyped SMS provider name with no endpoint fails with a clear reason and sends nothing', async () => {
  const realFetch = globalThis.fetch;
  let calls = 0;
  globalThis.fetch = (async () => { calls++; return new Response('{}'); }) as typeof fetch;
  try {
    await withEnv({ MESSAGING_PROVIDER: 'africastalkin', MESSAGING_SMS_URL: undefined, MESSAGING_VOICE_URL: undefined }, async () => {
      await assert.rejects(getMessaging().sendSms('+2348030000000', 'Hello'), /MESSAGING_NOT_CONFIGURED/);
      await assert.rejects(getMessaging().callWithMessage('+2348030000000', 'Hello'), /MESSAGING_NOT_CONFIGURED/);
    });
    assert.equal(calls, 0);
  } finally { globalThis.fetch = realFetch; }
});

test('the generic SMS vendor still sends when its endpoint is set', async () => {
  const realFetch = globalThis.fetch;
  const urls: string[] = [];
  globalThis.fetch = (async (url: any) => { urls.push(String(url)); return new Response('{}'); }) as typeof fetch;
  try {
    await withEnv({ MESSAGING_PROVIDER: 'othervendor', MESSAGING_SMS_URL: 'https://sms.example.test/send' }, async () => {
      await getMessaging().sendSms('+2348030000000', 'Hello');
    });
    assert.deepEqual(urls, ['https://sms.example.test/send']);
  } finally { globalThis.fetch = realFetch; }
});

test('a mistyped identity provider name with no settings is refused', async () => {
  await withEnv({ IDENTITY_PROVIDER: 'dojahh', IDENTITY_BASE_URL: undefined, IDENTITY_API_KEY: undefined }, async () => {
    await assert.rejects(getIdentityProvider(), /Identity provider "dojahh" is not configured/);
  });
  await withEnv({ IDENTITY_PROVIDER: 'othervendor', IDENTITY_BASE_URL: 'https://id.example.test', IDENTITY_API_KEY: 'k' }, async () => {
    assert.equal((await getIdentityProvider()).name, 'othervendor');
  });
});
