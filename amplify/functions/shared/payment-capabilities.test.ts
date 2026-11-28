import test from 'node:test';
import assert from 'node:assert/strict';
import { paymentCapabilities } from './payment-capabilities';
test('v4 payments require no v3 card credentials and do not advertise unconfigured cards', () => {
  const result = paymentCapabilities({ AMPLIFY_DATA_BUSINESS_ENV: 'prod' });
  assert.deepEqual(result.paymentMethods, ['BANK_TRANSFER', 'USSD']);
  assert.equal(result.hostedCardEnabled, false);
});
test('legacy hosted cards require an explicit opt-in', () => {
  assert.equal(paymentCapabilities({ FLW_HOSTED_CARDS_ENABLED: 'true' }).hostedCardEnabled, true);
  assert.equal(paymentCapabilities({ FLW_HOSTED_CARDS_ENABLED: 'false' }).hostedCardEnabled, false);
});

test('international cards are advertised only when hosted cards and merchant capability are enabled', () => {
  assert.equal(paymentCapabilities({ FLW_INTERNATIONAL_CARDS_ENABLED: 'true' }).internationalCardEnabled, false);
  assert.equal(paymentCapabilities({ FLW_HOSTED_CARDS_ENABLED: 'true' }).internationalCardEnabled, false);
  assert.equal(paymentCapabilities({ FLW_HOSTED_CARDS_ENABLED: 'true', FLW_INTERNATIONAL_CARDS_ENABLED: 'true' }).internationalCardEnabled, true);
});
