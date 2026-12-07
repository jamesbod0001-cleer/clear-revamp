import test from 'node:test';
import assert from 'node:assert/strict';
import { AdminGetUserCommand, ListUsersCommand } from '@aws-sdk/client-cognito-identity-provider';
import { requireStaffTotp } from './staff-totp';

const pool = (mfa: string[] | undefined, calls = { n: 0 }) => ({ calls, send: async (c: any) => {
  calls.n++;
  if (c instanceof ListUsersCommand) return { Users: [{ Username: 'staff-1' }] };
  if (c instanceof AdminGetUserCommand) return { UserMFASettingList: mfa };
  throw new Error('unexpected');
} });

test('staff with only a password are refused staff reads until an authenticator app is set up', async () => {
  await assert.rejects(requireStaffTotp(pool(undefined) as any, 'pool', 'sub-no-mfa'), /MFA_REQUIRED/);
  await assert.rejects(requireStaffTotp(pool(['SMS_MFA']) as any, 'pool', 'sub-sms-only'), /MFA_REQUIRED/);
});

test('an enrolled authenticator passes and is re-checked after five minutes', async () => {
  const c = pool(['SOFTWARE_TOKEN_MFA']);
  await requireStaffTotp(c as any, 'pool', 'sub-ok', 1_000);
  await requireStaffTotp(c as any, 'pool', 'sub-ok', 2_000);
  assert.equal(c.calls.n, 2);
  await requireStaffTotp(c as any, 'pool', 'sub-ok', 1_000 + 300_001);
  assert.equal(c.calls.n, 4);
});

test('a deployed function with no user pool refuses everyone; an odd id is never sent to the directory', async () => {
  process.env.AWS_LAMBDA_FUNCTION_NAME = 'fn';
  try { await assert.rejects(requireStaffTotp(pool(['SOFTWARE_TOKEN_MFA']) as any, undefined, 'sub-x'), /FORBIDDEN/); }
  finally { delete process.env.AWS_LAMBDA_FUNCTION_NAME; }
  const c = pool(['SOFTWARE_TOKEN_MFA']);
  await assert.rejects(requireStaffTotp(c as any, 'pool', 'a" or sub ^= "'), /FORBIDDEN/);
  assert.equal(c.calls.n, 0);
});
