import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { otpDelivery } from '../functions/cognito-custom-sms/resource';

test('codes go by SNS unless a real messaging provider is set, so Cleer\'s sender can always be attached', () => {
  assert.equal(otpDelivery({}), 'aws');
  assert.equal(otpDelivery({ MESSAGING_PROVIDER: 'mock' }), 'aws');
  assert.equal(otpDelivery({ MESSAGING_PROVIDER: 'termii' }), '');
  assert.equal(otpDelivery({ MESSAGING_PROVIDER: 'termii', OTP_DELIVERY: 'aws' }), 'aws');
});

test('Cleer\'s code sender is attached on every deployment, so no code that proves a number skips the number check', () => {
  const auth = readFileSync(new URL('../auth/resource.ts', import.meta.url), 'utf8');
  assert.match(auth, /^\s*senders: \{ sms: \{ handler: cognitoCustomSms \} \},$/m);
  assert.doesNotMatch(auth, /\? \{ senders:/);
});

test('the code sender tells the allowance which code it is, so reset codes are counted apart (shared/otp-send-limits.ts)', () => {
  const src = readFileSync(new URL('../functions/cognito-custom-sms/handler.ts', import.meta.url), 'utf8');
  assert.match(src, /requireOtpAllowance\(phone, process\.env, undefined, event\.triggerSource\)/);
});
