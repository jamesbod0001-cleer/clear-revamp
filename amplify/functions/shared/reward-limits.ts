/**
 * Limits on Cleer-paid perks that need a shared counter (the AI allowance table, which has an `id` key and TTL).
 *
 * - Levels: only the first few completed deals between the same two people each year count, so two accounts trading
 *   back and forth cannot climb to Gold (faster auto-release) or earn cashback on each other.
 * - Cashback: at most a set amount per person every 30 days; a big deal gets what is left.
 *
 * Fails closed in AWS: with no table, nothing counts and no cashback is paid. Offline tests without a store allow all.
 */
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { withinRateLimit } from './rate-limit';
import { REWARD_RULES } from './reward-eligibility';

const real = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const YEAR_SEC = 365 * 86_400, MONTH_SEC = 30 * 86_400;

// Tests put a store that counts like DynamoDB here.
function target(): { store: any; table: string | undefined } {
  const fake = (globalThis as any).__rewardLimitStore;
  return fake ? { store: fake, table: 'RewardLimits' } : { store: real, table: process.env.AI_BUDGET_TABLE };
}

/** Same key whichever of the two is buyer or seller. */
export const pairKey = (a: string, b: string) => [a, b].sort().join('#');

/** True when this completed deal between the two still counts toward levels (and so toward cashback). */
export async function partnerDealCounts(a: string, b: string, now = Date.now()): Promise<boolean> {
  if (!a || !b || a === b) return false;
  const { store, table } = target();
  if (!table) {
    if (process.env.AWS_LAMBDA_FUNCTION_NAME) return false;
    return true;
  }
  return withinRateLimit('level-pair', pairKey(a, b), REWARD_RULES.levelCountsPerPartnerPerYear, YEAR_SEC, store, table, now);
}

/**
 * Reserves up to `amount` of this person's 30-day cashback allowance and returns how much was granted (0 when the
 * allowance is used up). A big deal gets what is left of the allowance, never more.
 */
export async function cashbackAllowance(userId: string, amount: number, now = Date.now()): Promise<number> {
  if (!(amount > 0)) return 0;
  const { store, table } = target();
  if (!table) return process.env.AWS_LAMBDA_FUNCTION_NAME ? 0 : amount;
  const window = Math.floor(now / 1000 / MONTH_SEC), id = `CASHBACK#${userId}#${window}`;
  const cap = Math.round(REWARD_RULES.cashbackPer30DaysNgn * 100);
  for (let attempt = 0; attempt < 4; attempt++) {
    const used = Number((await store.send(new GetCommand({ TableName: table, Key: { id }, ConsistentRead: true }))).Item?.kobo ?? 0);
    const grant = Math.min(Math.round(amount * 100), cap - used);
    if (grant <= 0) return 0;
    try {
      await store.send(new UpdateCommand({
        TableName: table, Key: { id },
        UpdateExpression: 'SET expiresAt = :ttl, kobo = :next',
        ConditionExpression: used ? 'kobo = :used' : 'attribute_not_exists(kobo)',
        ExpressionAttributeValues: { ':next': used + grant, ':ttl': (window + 2) * MONTH_SEC, ...(used ? { ':used': used } : {}) },
      }));
      return grant / 100;
    } catch (e: any) {
      if (e?.name !== 'ConditionalCheckFailedException') throw e;
    }
  }
  return 0;
}
