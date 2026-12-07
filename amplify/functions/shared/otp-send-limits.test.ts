import { test } from 'node:test';
import assert from 'node:assert/strict';
import { requireOtpAllowance } from './otp-send-limits';

function counter() {
  const used = new Map<string, number>();
  const allow = async (name: string, subject: string, limit: number) => {
    const k = `${name}#${subject}`, n = used.get(k) ?? 0;
    if (n >= limit) return false;
    used.set(k, n + 1); return true;
  };
  return { used, allow };
}

test('one number gets five codes an hour, and a refused number takes nothing from the shared allowances', async () => {
  const c = counter();
  for (let i = 0; i < 5; i++) await requireOtpAllowance('+2348030000001', {}, c.allow);
  await assert.rejects(requireOtpAllowance('+2348030000001', {}, c.allow), /OTP_LIMIT_REACHED/);
  assert.equal(c.used.get('otpDay#all'), 5);
});

test('numbers outside Nigeria share a small daily allowance that Nigerian numbers do not touch', async () => {
  const c = counter(), env = { OTP_ABROAD_DAILY_CAP: '2' };
  await requireOtpAllowance('+14695550101', env, c.allow);
  await requireOtpAllowance('+447700900001', env, c.allow);
  await assert.rejects(requireOtpAllowance('+14695550102', env, c.allow), /OTP_LIMIT_REACHED/);
  await requireOtpAllowance('+2348030000002', env, c.allow);
});

test('every number together stops at the daily ceiling', async () => {
  const c = counter(), env = { OTP_DAILY_CAP: '3' };
  for (let i = 0; i < 3; i++) await requireOtpAllowance(`+23480300000${10 + i}`, env, c.allow);
  await assert.rejects(requireOtpAllowance('+2348030000099', env, c.allow), /OTP_LIMIT_REACHED/);
});
