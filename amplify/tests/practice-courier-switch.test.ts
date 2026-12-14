import test from 'node:test';
import assert from 'node:assert/strict';
import { practiceCourierOnLive } from '../functions/shared/business-env';
import { courierByName, enabledCouriers, practiceCourierOff } from '../functions/shared/providers/courier-provider';

const withEnv = (vars: Record<string, string | undefined>, run: () => void) => {
  const old = Object.fromEntries(Object.keys(vars).map(k => [k, process.env[k]]));
  for (const [k, v] of Object.entries(vars)) { if (v === undefined) delete process.env[k]; else process.env[k] = v; }
  try { run(); } finally { for (const [k, v] of Object.entries(old)) { if (v === undefined) delete process.env[k]; else process.env[k] = v; } }
};

test('only a testing deploy that asks for it keeps the practice courier with real payments on', () => {
  assert.equal(practiceCourierOnLive({ AWS_BRANCH: 'testing', PRACTICE_COURIER_ON_LIVE: 'true' }), 'true');
  assert.equal(practiceCourierOnLive({ AWS_BRANCH: 'testing' }), undefined);
  assert.equal(practiceCourierOnLive({ AWS_BRANCH: 'main', PRACTICE_COURIER_ON_LIVE: 'true' }), undefined, 'production can never have it');
  assert.equal(practiceCourierOnLive({ PRACTICE_COURIER_ON_LIVE: 'true' }), undefined);
});

test('with real payments on, the practice courier is left out unless the switch is set', () => {
  withEnv({ COURIER_PROVIDERS: 'mock', AMPLIFY_DATA_BUSINESS_ENV: 'prod', PRACTICE_COURIER_ON_LIVE: undefined }, () => {
    assert.equal(practiceCourierOff(), true);
    assert.deepEqual(enabledCouriers().map(c => c.name), []);
    assert.throws(() => courierByName('mock'), /not allowed/);
  });
  withEnv({ COURIER_PROVIDERS: 'mock', AMPLIFY_DATA_BUSINESS_ENV: 'prod', PRACTICE_COURIER_ON_LIVE: 'true' }, () => {
    assert.equal(practiceCourierOff(), false);
    assert.deepEqual(enabledCouriers().map(c => c.name), ['mock']);
    assert.equal(courierByName('mock').name, 'mock');
  });
  withEnv({ COURIER_PROVIDERS: 'mock', AMPLIFY_DATA_BUSINESS_ENV: 'sandbox', PRACTICE_COURIER_ON_LIVE: undefined }, () => {
    assert.deepEqual(enabledCouriers().map(c => c.name), ['mock']);
  });
});
