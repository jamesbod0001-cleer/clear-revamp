import test from 'node:test';
import assert from 'node:assert/strict';
import { requireSmsDestination, signupOtpCapabilities } from './otp-routing';

test('pending US/Canada origination fails closed while other E164 destinations remain eligible', () => {
  assert.throws(() => requireSmsDestination('+14695550123', {}), /SMS_DESTINATION_NOT_READY/);
  assert.throws(() => requireSmsDestination('+14165550123', { NANP_SMS_READY: 'false' }), /SMS_DESTINATION_NOT_READY/);
  assert.doesNotThrow(() => requireSmsDestination('+14695550123', { NANP_SMS_READY: 'true' }));
  assert.doesNotThrow(() => requireSmsDestination('+447700900123', {}));
  assert.throws(() => requireSmsDestination('4695550123', {}), /SMS_DESTINATION_INVALID/);
});
test('signup capabilities expose phone verification accurately without claiming WhatsApp or email delivery', () => {
  assert.deepEqual(signupOtpCapabilities({}), { signupOtpChannel: 'SMS', emailSignupEnabled: false, nanpSmsReady: false, whatsappOtpEnabled: false, voiceOtpEnabled: false, numberRecoveryEnabled: false, takeoverLockEnabled: false });
  assert.equal(signupOtpCapabilities({ VOICE_OTP_ENABLED: 'true' }).voiceOtpEnabled, true);
  assert.equal(signupOtpCapabilities({ NUMBER_RECOVERY_ENABLED: 'true' }).numberRecoveryEnabled, true);
  assert.equal(signupOtpCapabilities({ TAKEOVER_LOCK_ENABLED: 'true' }).takeoverLockEnabled, true);
  assert.equal(signupOtpCapabilities({ NANP_SMS_READY: 'true' }).nanpSmsReady, true);
});

test('email signup can be enabled independently of pending US SMS', () => {
  const caps = signupOtpCapabilities({ EMAIL_SIGNUP_ENABLED: 'true', NANP_SMS_READY: 'false' });
  assert.equal(caps.emailSignupEnabled, true); assert.equal(caps.signupOtpChannel, 'EMAIL'); assert.equal(caps.nanpSmsReady, false);
});
