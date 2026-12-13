/**
 * Restore missing ownership claims from stored verified evidence.
 * npx tsx scripts/backfill-identity-claims.ts <IdentityVerificationTable> <IdentityClaimTable> [--execute]
 * Existing claims are preserved. Historical evidence without a variant hash needs fresh verified evidence.
 */
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, ScanCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import { personClaimId, personVariantClaimId } from '../amplify/functions/shared/identity-policy';

const args = process.argv.slice(2);
const [evidenceTable, claimTable] = args.filter(arg => arg !== '--execute');
if (!evidenceTable || !claimTable) throw new Error('Usage: backfill-identity-claims.ts <IdentityVerificationTable> <IdentityClaimTable> [--execute]');
const execute = args.includes('--execute');
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const validHash = (hash: unknown): hash is string => typeof hash === 'string' && /^[a-f0-9]{64}$/.test(hash);

async function main() {
  let cursor: Record<string, any> | undefined;
  let missingVariant = 0, restored = 0, conflicts = 0;
  const evidenceByClaim = new Map<string, { id: string; userId: string }>();
  const disputedClaims = new Set<string>();
  do {
    const page = await db.send(new ScanCommand({ TableName: evidenceTable, ExclusiveStartKey: cursor,
      FilterExpression: '#status = :verified', ExpressionAttributeNames: { '#status': 'status' },
      ExpressionAttributeValues: { ':verified': 'VERIFIED' } }));
    cursor = page.LastEvaluatedKey;
    for (const row of page.Items ?? []) {
      if (!validHash(row.personVariantHash)) missingVariant++;
      if (!validHash(row.canonicalHash) || !row.userId) continue;
      const ids = new Set([row.canonicalHash]);
      if (validHash(row.personHash)) ids.add(personClaimId(row.personHash));
      if (validHash(row.personVariantHash)) ids.add(personVariantClaimId(row.personVariantHash));
      for (const id of ids) {
        const prior = evidenceByClaim.get(id);
        if (prior && prior.userId !== row.userId) disputedClaims.add(id);
        else evidenceByClaim.set(id, { id: row.id, userId: row.userId });
      }
    }
  } while (cursor);
  for (const [id, row] of evidenceByClaim) {
    if (disputedClaims.has(id)) {
      conflicts++;
      continue;
    }
    const claim = (await db.send(new GetCommand({ TableName: claimTable, Key: { id }, ConsistentRead: true }))).Item;
    if (claim) {
      if (claim.userId !== row.userId) conflicts++;
      continue;
    }
    if (execute) {
      const now = new Date().toISOString();
      try {
        await db.send(new TransactWriteCommand({ TransactItems: [
          { ConditionCheck: { TableName: evidenceTable, Key: { id: row.id },
            ConditionExpression: '#status = :verified AND userId = :owner',
            ExpressionAttributeNames: { '#status': 'status' },
            ExpressionAttributeValues: { ':verified': 'VERIFIED', ':owner': row.userId } } },
          { Put: { TableName: claimTable, ConditionExpression: 'attribute_not_exists(id)',
            Item: { id, userId: row.userId, createdAt: now, updatedAt: now, __typename: 'IdentityClaim' } } },
        ] }));
      } catch (error: any) {
        if (error.name !== 'TransactionCanceledException' ||
            !error.CancellationReasons?.some((reason: any) => reason.Code === 'ConditionalCheckFailed') ||
            !error.CancellationReasons.every((reason: any) => ['None', 'ConditionalCheckFailed'].includes(reason.Code))) throw error;
        conflicts++;
        continue;
      }
    }
    restored++;
  }
  console.log(JSON.stringify({ execute, claimsMissingOrRestored: restored, conflictingOrChangedClaims: conflicts, verifiedRowsWithoutVariantHash: missingVariant }));
  if (conflicts) process.exitCode = 2;
}
main().catch(error => { console.error(error); process.exitCode = 1; });
