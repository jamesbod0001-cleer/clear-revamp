import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

const directory = process.argv[2] ?? 'cdk.out';
const resources = readdirSync(directory)
  .filter(name => name.endsWith('.template.json'))
  .flatMap(name => Object.values(JSON.parse(readFileSync(join(directory, name), 'utf8')).Resources ?? {}));
const pools = resources.filter(resource => resource.Type === 'AWS::Cognito::UserPool');
assert.ok(pools.length, 'The synthesized templates must contain a Cognito user pool');
for (const pool of pools) {
  // The verified phone first: an email a stolen sign-in swapped in must not be where resets go
  // (amplify/functions/shared/contact-change.ts). Email stays for accounts with no verified phone (email sign-ups).
  assert.deepEqual(pool.Properties.AccountRecoverySetting?.RecoveryMechanisms, [
    { Name: 'verified_phone_number', Priority: 1 },
    { Name: 'verified_email', Priority: 2 },
  ], 'Password recovery must go to the verified phone first, then the verified email');
}
console.log('Cognito recovery goes to the verified phone first, then the verified email.');
