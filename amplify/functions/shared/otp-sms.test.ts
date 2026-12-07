import test from 'node:test';
import assert from 'node:assert/strict';
import { sendCodeSms } from './otp-sms';

test('code texts go the sign-up way: Termii for Nigerian numbers, AWS if Termii fails or for other numbers, else the provider', async () => {
  const sent: string[] = [];
  const deps = (env: any, termiiFails = false) => ({ env,
    termii: async () => { if (termiiFails) throw new Error('TERMII_SMS_REJECTED_500'); sent.push('termii'); return { messageId: '1' }; },
    sns: async () => { sent.push('sns'); }, messaging: async () => { sent.push('provider'); }, warn: () => {} });
  const aws = { OTP_DELIVERY: 'aws', TERMII_SMS_ENABLED: 'true' };
  await sendCodeSms('+2348031234567', 'x', deps(aws));
  await sendCodeSms('+2348031234567', 'x', deps(aws, true));
  await sendCodeSms('+447700900123', 'x', deps(aws));
  await sendCodeSms('+2348031234567', 'x', deps({ OTP_DELIVERY: 'aws', TERMII_SMS_ENABLED: 'false' }));
  await sendCodeSms('+2348031234567', 'x', deps({}));
  assert.deepEqual(sent, ['termii', 'sns', 'sns', 'sns', 'provider']);
});
