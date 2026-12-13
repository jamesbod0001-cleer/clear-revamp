/**
 * Rebuild cumulative pay-code usage from authoritative buyer VolumeLedger rows.
 * npx tsx scripts/backfill-pay-code-volume.ts <AgreementTable> <PaymentLinkTable> <VolumeLedgerTable> [--execute]
 * Uses a read-only preview by default. Each write links the source row to its counter atomically.
 */
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, ScanCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';

const args = process.argv.slice(2);
const [agreementTable, linkTable, ledgerTable] = args.filter(arg => arg !== '--execute');
if (!agreementTable || !linkTable || !ledgerTable) throw new Error('Usage: backfill-pay-code-volume.ts <AgreementTable> <PaymentLinkTable> <VolumeLedgerTable> [--execute]');
const execute = args.includes('--execute');
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const get = async (TableName: string, id: string) =>
  (await db.send(new GetCommand({ TableName, Key: { id }, ConsistentRead: true }))).Item;

async function main() {
  let cursor: Record<string, any> | undefined;
  let eligible = 0;
  let applied = 0;
  let conflicts = 0;
  do {
    const page = await db.send(new ScanCommand({ TableName: ledgerTable, ExclusiveStartKey: cursor }));
    cursor = page.LastEvaluatedKey;
    for (const row of page.Items ?? []) {
      if (row.payCodeCounterId || row.id !== `${row.agreementId}#${row.userId}` || !['COUNTED', 'RESERVED'].includes(row.status ?? 'COUNTED') ||
          !Number.isSafeInteger(Math.round(row.amount * 100)) || row.amount <= 0) continue;
      const agreement = await get(agreementTable, row.agreementId);
      if (agreement?.senderId !== row.userId || !agreement?.paymentLinkId) continue;
      const link = await get(linkTable, agreement.paymentLinkId);
      if (link?.guardState == null) continue;
      const id = `PAYCODE#${link.id}#${row.userId}`;
      eligible++;
      if (!execute) continue;
      const now = new Date().toISOString();
      try {
        await db.send(new TransactWriteCommand({ TransactItems: [
          { Update: { TableName: ledgerTable, Key: { id: row.id },
            UpdateExpression: 'SET payCodeCounterId = :counter, updatedAt = :now',
            ConditionExpression: 'attribute_exists(id) AND attribute_not_exists(payCodeCounterId) AND amount = :amount AND ' +
              (row.status === undefined ? 'attribute_not_exists(#status)' : '#status = :status'),
            ExpressionAttributeNames: { '#status': 'status' },
            ExpressionAttributeValues: { ':counter': id, ':now': now, ':amount': row.amount, ...(row.status === undefined ? {} : { ':status': row.status }) } } },
          { Update: { TableName: ledgerTable, Key: { id },
            UpdateExpression: 'SET userId = :user, agreementId = if_not_exists(agreementId, :deal), createdAt = if_not_exists(createdAt, :now), updatedAt = :now, #status = :reserved, #type = :type ADD amount :amount',
            ExpressionAttributeNames: { '#status': 'status', '#type': '__typename' },
            ExpressionAttributeValues: { ':user': row.userId, ':deal': row.agreementId, ':now': now, ':reserved': 'RESERVED', ':type': 'VolumeLedger', ':amount': row.amount } } },
        ] }));
        applied++;
      } catch (error: any) {
        if (error.name !== 'TransactionCanceledException' ||
            !error.CancellationReasons?.some((reason: any) => reason.Code === 'ConditionalCheckFailed') ||
            !error.CancellationReasons.every((reason: any) => ['None', 'ConditionalCheckFailed'].includes(reason.Code))) throw error;
        conflicts++;
      }
    }
  } while (cursor);
  console.log(JSON.stringify({ execute, eligible, applied, conflicts }));
  if (conflicts) process.exitCode = 2;
}
main().catch(error => { console.error(error); process.exitCode = 1; });
