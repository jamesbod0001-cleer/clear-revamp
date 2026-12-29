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

/** Counts in fixed windows like the real counter, against a clock the test moves. */
function clockedCounter() {
  let now = 0;
  const used = new Map<string, number>();
  const allow = async (name: string, subject: string, limit: number, windowSec: number) => {
    const k = `${name}#${subject}#${Math.floor(now / windowSec)}`, n = used.get(k) ?? 0;
    if (n >= limit) return false;
    used.set(k, n + 1); return true;
  };
  return { allow, wait: (sec: number) => { now += sec; } };
}

test('a stranger asking for reset codes cannot use up the codes the owner needs to sign in or confirm their number', async () => {
  const c = clockedCounter(), phone = '+2348030000003', reset = 'CustomSMSSender_ForgotPassword';
  // Ten reset requests in a row: only the first few are sent.
  let sent = 0;
  for (let i = 0; i < 10; i++) await requireOtpAllowance(phone, {}, c.allow, reset).then(() => sent++, () => undefined);
  assert.equal(sent, 3);
  // Sign-in and verification codes still go to the owner.
  for (let i = 0; i < 5; i++) await requireOtpAllowance(phone, {}, c.allow, 'CustomSMSSender_Authentication');
  // A quarter of an hour later the owner can ask for a reset again.
  c.wait(900);
  await requireOtpAllowance(phone, {}, c.allow, reset);
});

test('reset codes still stop at a daily cap per number, so a flood costs little', async () => {
  const c = clockedCounter(), phone = '+2348030000004', reset = 'CustomSMSSender_ForgotPassword';
  let sent = 0;
  for (let i = 0; i < 40; i++) { await requireOtpAllowance(phone, {}, c.allow, reset).then(() => sent++, () => undefined); c.wait(300); }
  assert.equal(sent, 12);
  await requireOtpAllowance(phone, {}, c.allow, 'CustomSMSSender_Authentication');
});
