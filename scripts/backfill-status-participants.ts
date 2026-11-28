/**
 * One-time testing backfill. StatusHistory rows are now readable only by the deal's participants,
 * so rows written before that change are hidden until they carry the participants of their deal,
 * milestone or dispute. Safe to re-run: rows that already have participants are skipped.
 *
 *   STATUS_SOURCE_API_ID=<testing api id> npx tsx scripts/backfill-status-participants.ts [--dry-run]
 */
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, ScanCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';

const TESTING_API = 'lcq52hc3hfgvdjlwgrpy4dksay';
const SOURCE: Record<string, string> = { AGREEMENT: 'Agreement', MILESTONE: 'Milestone', DISPUTE: 'Dispute' };

async function main() {
  const api = process.env.STATUS_SOURCE_API_ID;
  if (api !== TESTING_API) throw new Error('Testing API ID required');
  const dryRun = process.argv.includes('--dry-run');
  const db = DynamoDBDocumentClient.from(new DynamoDBClient({ region: 'eu-west-1' }));
  const table = (model: string) => `${model}-${api}-NONE`;
  const cache = new Map<string, string[] | null>();
  const participantsOf = async (type: string, id: string) => {
    const key = `${type}#${id}`;
    if (!cache.has(key)) {
      const model = SOURCE[type];
      const r = model ? await db.send(new GetCommand({ TableName: table(model), Key: { id }, ProjectionExpression: 'participants' })) : null;
      const list = (r?.Item?.participants as string[] | undefined)?.filter(Boolean) ?? [];
      cache.set(key, list.length ? list : null);
    }
    return cache.get(key)!;
  };

  let scanned = 0, updated = 0, orphaned = 0, key: Record<string, unknown> | undefined;
  do {
    const page = await db.send(new ScanCommand({
      TableName: table('StatusHistory'), ExclusiveStartKey: key, Limit: 200,
      ProjectionExpression: 'id, entityType, entityId, participants',
    }));
    for (const row of page.Items ?? []) {
      scanned++;
      if (Array.isArray(row.participants) && row.participants.length) continue;
      const participants = await participantsOf(String(row.entityType), String(row.entityId));
      if (!participants) { orphaned++; continue; }
      if (!dryRun) {
        await db.send(new UpdateCommand({
          TableName: table('StatusHistory'), Key: { id: row.id },
          UpdateExpression: 'SET participants = :p',
          ConditionExpression: 'attribute_exists(id)',
          ExpressionAttributeValues: { ':p': participants },
        }));
      }
      updated++;
    }
    key = page.LastEvaluatedKey;
  } while (key);
  console.info(JSON.stringify({ scanned, updated, orphaned, dryRun }));
}

main().catch((error) => { console.error(error); process.exitCode = 1; });
