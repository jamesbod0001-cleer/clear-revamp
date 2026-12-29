import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand } from '@aws-sdk/lib-dynamodb';
import type { CacResult } from './providers/identity-provider';

type Store = { send: (command: any) => Promise<any> };
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));

/** How long a CAC register answer is reused. Short, so a business that changes status is seen again soon. */
export const CAC_CACHE_SECONDS = 15 * 60;

/**
 * Each CAC lookup is a paid provider call. The answer for a BN/RC number is the same for everyone, so it is kept for
 * a few minutes in the shared rate table (AI_BUDGET_TABLE, which has TTL) and reused instead of paying again.
 * Only the basic register answer is kept, never the list of directors. Returns null when nothing usable is cached.
 * Cache problems never block a lookup: the caller just asks the provider.
 */
export async function cachedCac(type: string, number: string, store: Store = db, table = process.env.AI_BUDGET_TABLE,
  now = Date.now()): Promise<CacResult | null> {
  if (!table) return null;
  try {
    const { Item } = await store.send(new GetCommand({ TableName: table, Key: { id: `CAC#${type}#${number}` } }));
    if (!Item || typeof Item.expiresAt !== 'number' || Item.expiresAt * 1000 <= now) return null;
    return { found: Item.found === true, name: Item.name ?? undefined, status: Item.status ?? undefined };
  } catch (e: any) {
    console.error('CAC_CACHE_READ_FAILED', { error: e?.name });
    return null;
  }
}

export async function saveCac(type: string, number: string, cac: CacResult, store: Store = db,
  table = process.env.AI_BUDGET_TABLE, now = Date.now()) {
  if (!table) return;
  try {
    await store.send(new PutCommand({ TableName: table, Item: {
      id: `CAC#${type}#${number}`, found: !!cac.found, name: cac.name ?? null, status: cac.status ?? null,
      expiresAt: Math.floor(now / 1000) + CAC_CACHE_SECONDS,
    } }));
  } catch (e: any) {
    console.error('CAC_CACHE_WRITE_FAILED', { error: e?.name });
  }
}
