import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, UpdateCommand } from '@aws-sdk/lib-dynamodb';

const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));

/**
 * Atomic fixed-window counter shared by every Lambda instance. Returns false once `limit` calls were made in the
 * current window. Rows expire through the table's TTL. Uses the AI allowance table, which has an `id` key and TTL.
 */
export async function withinRateLimit(name: string, subject: string, limit: number, windowSec: number, store: any = db,
  table = process.env.AI_BUDGET_TABLE, now = Date.now()): Promise<boolean> {
  if (!table) {
    if (process.env.AWS_LAMBDA_FUNCTION_NAME) throw new Error('RATE_LIMIT_UNAVAILABLE');
    // Offline tests only: a test may hand in a counter to exercise a limit.
    const counts: Map<string, number> | undefined = (globalThis as any).__rateCounts;
    if (!counts) return true;
    const key = `${name}#${subject}`, used = counts.get(key) ?? 0;
    if (used >= limit) return false;
    counts.set(key, used + 1);
    return true;
  }
  const window = Math.floor(now / 1000 / windowSec);
  try {
    await store.send(new UpdateCommand({
      TableName: table,
      Key: { id: `RATE#${name}#${subject}#${window}` },
      UpdateExpression: 'SET expiresAt = :ttl ADD calls :one',
      ConditionExpression: 'attribute_not_exists(calls) OR calls < :limit',
      ExpressionAttributeValues: { ':one': 1, ':limit': limit, ':ttl': (window + 2) * windowSec },
    }));
    return true;
  } catch (e: any) {
    if (e?.name === 'ConditionalCheckFailedException') return false;
    throw e;
  }
}
