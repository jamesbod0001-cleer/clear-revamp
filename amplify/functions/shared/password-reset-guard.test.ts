import assert from 'node:assert/strict';
import test from 'node:test';
import { passwordResetAtMs, recordPasswordReset, releaseCoolOffMs } from './password-reset-guard';
import { agreementPatch, milestonePatch } from './client-write-rules';
import { RULES } from './rules';

const H = 3_600_000;
const now = Date.parse('2026-12-08T10:00:00Z');

/** A table that keeps what it is given, as the sign-in service and the release path would see it. */
function table() {
  const rows = new Map<string, any>();
  return { rows, send: async (command: any) => {
    const input = command.input;
    if (command.constructor.name === 'PutCommand') { rows.set(input.Item.id, input.Item); return {}; }
    return { Item: rows.get(input.Key.id) };
  } };
}

test('with no recent reset, a release waits the usual cool-off', () => {
  assert.equal(releaseCoolOffMs(now, 0), RULES.release.coolOffMs);
  assert.equal(RULES.release.coolOffMs, 2 * H);
});

test('a release soon after a reset is sent when 24 hours from the reset are up', () => {
  assert.equal(RULES.security.passwordResetReleaseWaitMs, 24 * H);
  assert.equal(releaseCoolOffMs(now, now - 10 * 60_000), 24 * H - 10 * 60_000, 'ten minutes after the reset');
  assert.equal(releaseCoolOffMs(now, now - 20 * H), 4 * H, 'twenty hours after the reset');
});

test('once less than the usual cool-off is left, the usual cool-off applies again', () => {
  assert.equal(releaseCoolOffMs(now, now - 23 * H), 2 * H);
  assert.equal(releaseCoolOffMs(now, now - 24 * H), 2 * H);
  assert.equal(releaseCoolOffMs(now, now - 5 * 24 * H), 2 * H);
});

test('a reset time ahead of the clock never makes the wait longer than 24 hours', () => {
  assert.equal(releaseCoolOffMs(now, now + 6 * H), 24 * H);
});

test('the reset is written for the person and read back for the same person only', async () => {
  const t = table();
  assert.equal(await recordPasswordReset('buyer-1', now, t, 'Security'), true);
  assert.equal(await passwordResetAtMs('buyer-1', t, 'Security'), now);
  assert.equal(await passwordResetAtMs('seller-9', t, 'Security'), 0);
  const row = t.rows.get('PWRESET#buyer-1');
  assert.equal(row.expiresAt, Math.ceil((now + 24 * H) / 1000) + 3600, 'the row outlives the wait by an hour, then expires');
});

test('with no table set, nothing is written and nobody is held', async () => {
  const never = { send: async () => assert.fail('must not be called') };
  assert.equal(await recordPasswordReset('buyer-1', now, never, undefined), false);
  assert.equal(await passwordResetAtMs('buyer-1', never, undefined), 0);
  assert.equal(await recordPasswordReset('', now, never, 'Security'), false);
});

test('the payout time on a released deal and a released milestone follows the wait', async () => {
  const t = table();
  await recordPasswordReset('buyer-1', now - H, t, 'Security');
  const wait = releaseCoolOffMs(now, await passwordResetAtMs('buyer-1', t, 'Security'));
  const deal = agreementPatch({ status: 'PROCESSING_RELEASE' }, { status: 'READY_FOR_RELEASE' }, now, wait);
  assert.equal(deal.releaseEligibleAt, new Date(now + 23 * H).toISOString());
  const stage = milestonePatch({ status: 'PROCESSING_RELEASE' }, { status: 'READY_FOR_RELEASE' }, now, wait);
  assert.equal(stage.releaseEligibleAt, new Date(now + 23 * H).toISOString());
  // Someone who has not reset is not touched, and neither is a caller that passes no wait.
  const other = agreementPatch({ status: 'PROCESSING_RELEASE' }, { status: 'READY_FOR_RELEASE' }, now,
    releaseCoolOffMs(now, await passwordResetAtMs('buyer-2', t, 'Security')));
  assert.equal(other.releaseEligibleAt, new Date(now + 2 * H).toISOString());
  assert.equal(agreementPatch({ status: 'PROCESSING_RELEASE' }, { status: 'READY_FOR_RELEASE' }, now).releaseEligibleAt, new Date(now + 2 * H).toISOString());
});
