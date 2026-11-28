import { test } from 'node:test';
import assert from 'node:assert/strict';
import { discoverableByPhone, profileFromClaims, verifiedPhone } from './contact-verification';
import { checkUserUpdate } from './write-guard-rules';
test('email-only ownership cannot claim a phone-locked agreement or be found by an unproved phone', () => {
  assert.equal(verifiedPhone({ phone_number: '+14695550123', email_verified: true, phone_number_verified: false }), undefined);
  assert.equal(verifiedPhone({ phone_number: '+14695550123', phone_number_verified: 'false' }), undefined);
  assert.equal(verifiedPhone({ phone_number: '+14695550123', phone_number_verified: 'true' }), '+14695550123');
  assert.equal(discoverableByPhone({ isPhoneVerified: false }), false);
  assert.equal(discoverableByPhone({ isPhoneVerified: true }), true);
});
test('profile verification comes from token claims and phone changes require a server verification flow', () => {
  const profile = profileFromClaims('sub', { phone_number: '+14695550123', email: 'test@example.com', email_verified: true, phone_number_verified: false }, 'eu-west-1:11111111-1111-4111-8111-111111111111');
  assert.equal(profile.isPhoneVerified, false); assert.equal(profile.isEmailVerified, true);
  assert.throws(() => profileFromClaims('sub', { phone_number: '+14695550123' }, profile.identityId), /CONTACT_VERIFICATION_REQUIRED/);
  assert.equal(checkUserUpdate({ phoneNumber: '+14695559999' }, profile), 'LOCKED_FIELD_phoneNumber');
});
