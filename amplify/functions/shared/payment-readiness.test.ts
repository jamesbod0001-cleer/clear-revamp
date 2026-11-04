import test from 'node:test';
import assert from 'node:assert/strict';
import { assertPaymentsAvailable } from './payment-readiness';
test('real money is held before webhook cutover, even when v4 credentials are valid', () => {
  assert.throws(() => assertPaymentsAvailable({ AMPLIFY_DATA_BUSINESS_ENV: 'prod' }), /PAYMENTS_UNAVAILABLE/);
  assert.throws(() => assertPaymentsAvailable({ AMPLIFY_DATA_BUSINESS_ENV: 'prod', FLW_PAYMENTS_READY: 'false' }), /PAYMENTS_UNAVAILABLE/);
  assert.doesNotThrow(() => assertPaymentsAvailable({ AMPLIFY_DATA_BUSINESS_ENV: 'prod', FLW_PAYMENTS_READY: 'true' }));
  assert.doesNotThrow(() => assertPaymentsAvailable({ AMPLIFY_DATA_BUSINESS_ENV: 'sandbox' }));
});
