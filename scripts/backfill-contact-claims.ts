/**
 * One email and one phone per account, for accounts made before the rule existed. Testing only.
 *
 *   AWS_REGION=eu-west-1 npx tsx scripts/backfill-contact-claims.ts <UserTable> <IdentityClaimTable> <ExceptionCaseTable> [--execute]
 *
 * Oldest account first, it claims each account's confirmed phone and confirmed email (canonical form: Gmail dots
 * and +tags ignored). A contact already held by another live account is listed for staff as a DUPLICATE_ACCOUNT
 * case. Nobody is closed or changed. Without --execute it only prints what it would do.
 */
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, PutCommand, ScanCommand } from '@aws-sdk/lib-dynamodb';
import { contactClaimId } from '../amplify/functions/shared/contact-claims';

const [userTable, claimTable, caseTable] = process.argv.slice(2).filter(a => !a.startsWith('--'));
const execute = process.argv.includes('--execute');
if (!userTable || !claimTable || !caseTable) throw new Error('Usage: backfill-contact-claims.ts <UserTable> <IdentityClaimTable> <ExceptionCaseTable> [--execute]');
if (process.env.AWS_REGION !== 'eu-west-1') throw new Error('Set AWS_REGION=eu-west-1 (testing).');

const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}));
async function scan(table: string) {
  const rows: Record<string, any>[] = [];
  let start: Record<string, any> | undefined;
  do {
    const page = await ddb.send(new ScanCommand({ TableName: table, ExclusiveStartKey: start }));
    rows.push(...(page.Items ?? []));
    start = page.LastEvaluatedKey;
  } while (start);
  return rows;
}

async function main() {
const users = (await scan(userTable)).filter(u => u.accountStatus !== 'CLOSED')
  .sort((a, b) => String(a.createdAt ?? '').localeCompare(String(b.createdAt ?? '')));
const held = new Map((await scan(claimTable)).map(c => [c.id as string, c.userId as string]));
let claimed = 0, duplicates = 0;
for (const u of users) {
  const contacts: [string, string | undefined][] = [
    ['phone', u.isPhoneVerified === true ? contactClaimId('PHONE', u.phoneNumber) : undefined],
    ['email', u.isEmailVerified === true ? contactClaimId('EMAIL', u.email) : undefined],
  ];
  for (const [kind, id] of contacts) {
    if (!id) continue;
    const holder = held.get(id);
    if (holder === u.id) continue;
    if (holder) {
      duplicates++;
      console.log(`DUPLICATE ${kind}: account ${u.id} shares it with ${holder}`);
      // A fixed id per account and contact kind, so running the script again does not open the same case twice.
      if (execute) await ddb.send(new PutCommand({ TableName: caseTable, ConditionExpression: 'attribute_not_exists(id)', Item: { id: `DUPCONTACT-${kind}-${u.id}`, __typename: 'ExceptionCase', kind: 'DUPLICATE_ACCOUNT',
        severity: 'MEDIUM', status: 'OPEN', userId: u.id, createdAt: new Date().toISOString(), updatedAt: new Date().toISOString(),
        summary: `This account's confirmed ${kind} is also on an older account (${holder})`,
        suggestedAction: 'Check whether one person holds both accounts. Rewards already need a verified ID; close or merge only after talking to the customer.' } }))
        .catch(e => { if (e?.name !== 'ConditionalCheckFailedException') throw e; });
      continue;
    }
    held.set(id, u.id); claimed++;
    if (execute) await ddb.send(new PutCommand({ TableName: claimTable, Item: { id, userId: u.id, __typename: 'IdentityClaim', createdAt: new Date().toISOString(), updatedAt: new Date().toISOString() },
      ConditionExpression: 'attribute_not_exists(id)' }));
  }
}
console.log(`${execute ? 'Claimed' : 'Would claim'} ${claimed} contacts; ${duplicates} shared with an older account${execute ? ' (cases opened)' : ''}.`);
}
main().catch(e => { console.error(e); process.exit(1); });
