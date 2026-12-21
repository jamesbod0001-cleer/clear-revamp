import test from 'node:test';
import assert from 'node:assert/strict';
import { notificationFromEmail, messagingProvider } from '../config';
import { notificationAvailability } from '../functions/shared/notification-preferences';
import { getMessaging } from '../functions/shared/providers/messaging-provider';

const withEnv = async (values: Record<string, string | undefined>, run: () => unknown) => {
  const before = Object.fromEntries(Object.keys(values).map(k => [k, process.env[k]]));
  for (const [k, v] of Object.entries(values)) { if (v === undefined) delete process.env[k]; else process.env[k] = v; }
  try { await run(); } finally {
    for (const [k, v] of Object.entries(before)) { if (v === undefined) delete process.env[k]; else process.env[k] = v; }
  }
};

test('notification email falls back to a sender the deployment already uses', () => {
  assert.equal(notificationFromEmail({ NOTIFICATION_FROM_EMAIL: 'n@cleer.test', OTP_EMAIL_FROM: 'o@cleer.test' }), 'n@cleer.test');
  assert.equal(notificationFromEmail({ OTP_EMAIL_FROM: 'o@cleer.test', STATEMENT_FROM_EMAIL: 's@cleer.test' }), 'o@cleer.test');
  assert.equal(notificationFromEmail({ CLEER_AUTH_EMAIL_MODE: 'DEVELOPER', CLEER_AUTH_FROM_EMAIL: 'a@cleer.test', CLEER_AUTH_EMAIL_SOURCE_ARN: 'arn' }), 'a@cleer.test');
  // Cognito's own sender (no SES identity) is not one we can send from.
  assert.equal(notificationFromEmail({ CLEER_AUTH_FROM_EMAIL: 'a@cleer.test' }), '');
  assert.equal(notificationFromEmail({ STATEMENT_FROM_EMAIL: 'Cleer <s@cleer.test>' }), 'Cleer <s@cleer.test>');
  assert.equal(notificationFromEmail({}), '');
});

test('SMS notifications use Termii when its SMS is on and no provider is named, else the mock', () => {
  assert.equal(messagingProvider({ TERMII_SMS_ENABLED: 'true' }), 'termii');
  assert.equal(messagingProvider({ TERMII_SMS_ENABLED: 'false' }), 'mock');
  assert.equal(messagingProvider({}), 'mock');
  assert.equal(messagingProvider({ TERMII_SMS_ENABLED: 'true', MESSAGING_PROVIDER: 'africastalking' }), 'africastalking');
});

test('the app offers email once a sender is set and SMS once a real provider is set', async () => {
  await withEnv({ NOTIFICATION_FROM_EMAIL: undefined, MESSAGING_PROVIDER: 'mock' }, () => {
    const a = notificationAvailability();
    assert.equal(a.email, false); assert.equal(a.sms, false);
  });
  await withEnv({ NOTIFICATION_FROM_EMAIL: 'o@cleer.test', MESSAGING_PROVIDER: 'termii' }, () => {
    const a = notificationAvailability();
    assert.equal(a.email, true); assert.equal(a.sms, true);
  });
});

test('the termii provider sends through Termii with its guards: Nigerian numbers only, key only to termii.com', async () => {
  const realFetch = globalThis.fetch;
  const calls: { url: string; body: any }[] = [];
  globalThis.fetch = (async (url: any, options: any) => {
    calls.push({ url: String(url), body: JSON.parse(String(options?.body)) });
    return Response.json({ code: 'ok', message_id: '123' });
  }) as typeof fetch;
  try {
    const env = { MESSAGING_PROVIDER: 'termii', TERMII_SMS_ENABLED: 'true', TERMII_SMS_BASE_URL: 'https://v4.api.termii.com', TERMII_API_KEY: 'termii-key', TERMII_SMS_SENDER_ID: undefined, AMPLIFY_DATA_BUSINESS_ENV: undefined };
    await withEnv(env, async () => {
      const m = getMessaging();
      assert.equal(m.name, 'termii');
      await m.sendSms('+2348021234567', 'Cleer: your payment arrived. Open the app for details.');
      await assert.rejects(m.sendSms('+447700900123', 'Cleer: hello'), /TERMII_SMS_INVALID/);
      await assert.rejects(m.sendSms('+2348021234567', 'x'.repeat(1000)), /TERMII_SMS_INVALID/);
      await assert.rejects(m.callWithMessage('+2348021234567', 'hello'), /MESSAGING_NOT_CONFIGURED/);
    });
    await withEnv({ ...env, TERMII_SMS_BASE_URL: 'https://evil.example' }, async () => {
      await assert.rejects(getMessaging().sendSms('+2348021234567', 'Cleer: hi'), /TERMII_SMS_NOT_READY/);
    });
    await withEnv({ ...env, TERMII_SMS_ENABLED: 'false' }, async () => {
      await assert.rejects(getMessaging().sendSms('+2348021234567', 'Cleer: hi'), /TERMII_SMS_INVALID/);
    });
    assert.equal(calls.length, 1);
    assert.equal(calls[0].url, 'https://v4.api.termii.com/api/sms/send');
    assert.equal(calls[0].body.to, '2348021234567');
    assert.equal(calls[0].body.from, 'Cleer');
    assert.equal(calls[0].body.channel, 'dnd');
  } finally { globalThis.fetch = realFetch; }
});
