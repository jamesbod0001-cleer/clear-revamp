import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

test('Cognito threat protection is on in log-only mode on every deployment', () => {
  const backend = readFileSync(new URL('../backend.ts', import.meta.url), 'utf8');
  assert.match(backend, /^cfnUserPool\.userPoolTier = 'PLUS';$/m);
  assert.match(backend, /^cfnUserPool\.userPoolAddOns = \{ advancedSecurityMode: 'AUDIT' \};$/m);
});
