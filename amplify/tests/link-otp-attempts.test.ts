import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { GetCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { checkLinkOtp, LINK_OTP } from '../functions/shared/link-otp';

/** A store that honours the write condition, as the real table does. */
function table(item: any) {
  return { item, send: async (c: any) => {
    if (c instanceof GetCommand) return { Item: item ? { ...item } : undefined };
    if (c instanceof UpdateCommand) {
      const step = c.input.ExpressionAttributeValues![':one'] ?? c.input.ExpressionAttributeValues![':back'];
      if (c.input.ConditionExpression && (!item || !(item.attempts < c.input.ExpressionAttributeValues![':max']))) throw Object.assign(new Error('no'), { name: 'ConditionalCheckFailedException' });
      item.attempts += step;
      return {};
    }
    throw new Error('unexpected');
  } };
}

test('a burst of parallel wrong guesses cannot get past the attempt cap', async () => {
  const store = table({ codeHash: 'never-matches', attempts: 0, expiresAt: 2_000_000 });
  const guesses = await Promise.all(Array.from({ length: 40 }, (_, i) => checkLinkOtp('a1', String(100000 + i), { store, table: 'T', now: 1_000 })));
  assert.ok(guesses.every(ok => ok === false));
  assert.equal(store.item.attempts, LINK_OTP.maxAttempts);
});

test('once the attempts are spent the code is refused without being compared', async () => {
  const store = table({ codeHash: 'x', attempts: LINK_OTP.maxAttempts, expiresAt: 2_000_000 });
  let reads = 0; const send = store.send; store.send = async (c: any) => { if (c instanceof GetCommand) reads++; return send(c); };
  assert.equal(await checkLinkOtp('a1', '123456', { store, table: 'T', now: 1_000 }), false);
  assert.equal(reads, 0);
});
