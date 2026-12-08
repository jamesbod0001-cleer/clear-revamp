import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand } from '@aws-sdk/lib-dynamodb';

const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const memory = new Map<string, { value: unknown; until: number }>();

/**
 * Small values kept for a while (a shop's website, what was found there), shared by every Lambda instance. Uses the
 * AI allowance table, which has an `id` key and a TTL. Never throws: a cache that is down only means doing the work again.
 */
export async function cacheGet<T>(id: string, store: any = db, table = process.env.AI_BUDGET_TABLE, now = Date.now()): Promise<T | null> {
  if (!table) {
    const hit = memory.get(id);
    return hit && hit.until > now ? hit.value as T : null;
  }
  try {
    const r = await store.send(new GetCommand({ TableName: table, Key: { id: `CACHE#${id}` } }));
    // The table deletes expired rows late, so the time is checked here too.
    return r.Item && Number(r.Item.expiresAt) * 1000 > now ? JSON.parse(String(r.Item.value)) as T : null;
  } catch {
    return null;
  }
}

export async function cachePut(id: string, value: unknown, ttlSec: number, store: any = db, table = process.env.AI_BUDGET_TABLE, now = Date.now()): Promise<void> {
  if (!table) {
    memory.set(id, { value, until: now + ttlSec * 1000 });
    return;
  }
  try {
    await store.send(new PutCommand({ TableName: table, Item: { id: `CACHE#${id}`, value: JSON.stringify(value), expiresAt: Math.floor(now / 1000) + ttlSec } }));
  } catch { /* Worked out again next time. */ }
}
