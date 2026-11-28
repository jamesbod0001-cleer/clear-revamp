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
  assert.deepEqual(pool.Properties.AccountRecoverySetting?.RecoveryMechanisms, [
    { Name: 'verified_email', Priority: 1 },
    { Name: 'verified_phone_number', Priority: 2 },
  ], 'Password recovery must support verified email and phone');
}
console.log('Cognito recovery supports both verified contact methods.');
