import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const table = (name: string) => {
  const value = process.env[`${name}_TABLE_NAME`];
  if (!value) throw new Error(`Missing ${name} table configuration`);
  return value;
};
const conditional = (e: any) => e.name === 'TransactionCanceledException' && e.CancellationReasons?.some((r: any) => r.Code === 'ConditionalCheckFailed') && e.CancellationReasons.every((r: any) => ['None', 'ConditionalCheckFailed'].includes(r.Code));
const read = async (name: string, id: string) => (await ddb.send(new GetCommand({ TableName: table(name), Key: { id }, ConsistentRead: true }))).Item;

/** One reward per referred account. The credit, paid status and account marker commit together. */
export async function awardReferral(client: any, referral: any, agreement: any): Promise<boolean> {
  if (client.referralMoney) return client.referralMoney.award(referral, agreement);
  if (!referral.refereeId || referral.refereeId === referral.referrerId || [agreement.senderId, agreement.recipientId].includes(referral.referrerId)) return false;
  try {
    await ddb.send(new TransactWriteCommand({ TransactItems: [
      { Update: { TableName: table('REFERRAL'), Key: { id: referral.id }, ConditionExpression: '#status = :joined',
        UpdateExpression: 'SET #status = :paid, qualifyingAgreementId = :a, qualifyingAmount = :amount, updatedAt = :at', ExpressionAttributeNames: { '#status': 'status' },
        ExpressionAttributeValues: { ':joined': 'JOINED', ':paid': 'PAID', ':a': agreement.id, ':amount': agreement.amount, ':at': new Date().toISOString() } } },
      { Update: { TableName: table('USER'), Key: { id: referral.refereeId }, ConditionExpression: 'attribute_exists(id) AND attribute_not_exists(referralRewardedId)',
        UpdateExpression: 'SET referralRewardedId = :r', ExpressionAttributeValues: { ':r': referral.id } } },
      { Update: { TableName: table('USER'), Key: { id: referral.referrerId }, ConditionExpression: 'attribute_exists(id)', UpdateExpression: 'ADD referralBalance :amount',
        ExpressionAttributeValues: { ':amount': referral.rewardAmount ?? 1000 } } },
    ] }));
    return true;
  } catch (e) {
    if (!conditional(e)) throw e;
    const row = await read('REFERRAL', referral.id), user = await read('USER', referral.refereeId);
    if (row?.status === 'PAID' || user?.referralRewardedId) return false;
    throw e;
  }
}

/** Never create a cashback marker separately from its balance credit. */
export async function awardCashback(client: any, credit: any): Promise<boolean> {
  if (client.referralMoney) return client.referralMoney.cashback(credit);
  try {
    await ddb.send(new TransactWriteCommand({ TransactItems: [
      { Put: { TableName: table('CASHBACK'), Item: { ...credit, __typename: 'CashbackCredit', updatedAt: credit.createdAt }, ConditionExpression: 'attribute_not_exists(id)' } },
      { Update: { TableName: table('USER'), Key: { id: credit.userId }, ConditionExpression: 'attribute_exists(id)', UpdateExpression: 'ADD referralBalance :a', ExpressionAttributeValues: { ':a': credit.amount } } },
    ] })); return true;
  } catch (e) { if (conditional(e) && await read('CASHBACK', credit.id)) return false; throw e; }
}

/** A durable pending withdrawal and balance debit are inseparable. No automatic restoration on uncertain provider replies. */
export async function claimWithdrawal(client: any, withdrawal: any): Promise<boolean> {
  if (client.referralMoney) return client.referralMoney.withdraw(withdrawal);
  try {
    await ddb.send(new TransactWriteCommand({ TransactItems: [
      { Put: { TableName: table('WITHDRAWAL'), Item: { ...withdrawal, __typename: 'ReferralWithdrawal', updatedAt: withdrawal.createdAt }, ConditionExpression: 'attribute_not_exists(id)' } },
      { Update: { TableName: table('USER'), Key: { id: withdrawal.userId }, ConditionExpression: 'attribute_exists(id) AND referralBalance = :amount',
        UpdateExpression: 'SET referralBalance = :zero', ExpressionAttributeValues: { ':amount': withdrawal.amount, ':zero': 0 } } },
    ] })); return true;
  } catch (e) { if (conditional(e)) return false; throw e; }
}

/** Only a signed terminal failure restores funds; retrying a webhook cannot restore them twice. */
export async function settleWithdrawal(client: any, withdrawal: any, succeeded: boolean) {
  if (client.referralMoney) return client.referralMoney.settle(withdrawal, succeeded);
  const items: any[] = [{ Update: { TableName: table('WITHDRAWAL'), Key: { id: withdrawal.id }, ConditionExpression: '#s = :pending',
    UpdateExpression: 'SET #s = :next, updatedAt = :at', ExpressionAttributeNames: { '#s': 'status' }, ExpressionAttributeValues: { ':pending': 'PENDING', ':next': succeeded ? 'SUCCESSFUL' : 'FAILED', ':at': new Date().toISOString() } } }];
  if (!succeeded) items.push({ Update: { TableName: table('USER'), Key: { id: withdrawal.userId }, ConditionExpression: 'attribute_exists(id)', UpdateExpression: 'ADD referralBalance :a', ExpressionAttributeValues: { ':a': withdrawal.amount } } });
  try { await ddb.send(new TransactWriteCommand({ TransactItems: items })); }
  catch (e) { if (!conditional(e)) throw e; const current = await read('WITHDRAWAL', withdrawal.id); if (!current || current.status === 'PENDING') throw e; }
}

/** Bind a referral once. Deterministic ID also makes a retry repairable after an interrupted onboarding response. */
export async function bindReferral(client: any, row: any): Promise<void> {
  if (client.referralMoney) return client.referralMoney.bind(row);
  try {
    await ddb.send(new TransactWriteCommand({ TransactItems: [
      { Put: { TableName: table('REFERRAL'), Item: { ...row, __typename: 'Referral', updatedAt: row.createdAt }, ConditionExpression: 'attribute_not_exists(id)' } },
      { Update: { TableName: table('USER'), Key: { id: row.refereeId }, ConditionExpression: 'attribute_exists(id) AND (attribute_not_exists(referredByCode) OR attribute_type(referredByCode, :null) OR referredByCode = :code)',
        UpdateExpression: 'SET referredByCode = :code', ExpressionAttributeValues: { ':code': row.code, ':null': 'NULL' } } },
    ] }));
  } catch (e) { if (!conditional(e)) throw e; const current = await read('REFERRAL', row.id); if (!current || current.code !== row.code || current.referrerId !== row.referrerId) throw e; }
}

/** Pay for a boost from the rewards balance. The purchase, debit and listing boost date commit together or not at all. */
export async function spendRewardsOnBoost(client: any, boost: { id: string; listingId: string; ownerId: string; amount: number; startsAt: string; endsAt: string; storefrontId: string; createdAt: string }): Promise<boolean> {
  if (client.referralMoney?.boost) return client.referralMoney.boost(boost);
  try {
    await ddb.send(new TransactWriteCommand({ TransactItems: [
      { Put: { TableName: table('BOOST'), Item: { ...boost, __typename: 'ListingBoost', updatedAt: boost.createdAt }, ConditionExpression: 'attribute_not_exists(id)' } },
      { Update: { TableName: table('USER'), Key: { id: boost.ownerId }, ConditionExpression: 'attribute_exists(id) AND referralBalance >= :price',
        UpdateExpression: 'SET referralBalance = referralBalance - :price', ExpressionAttributeValues: { ':price': boost.amount } } },
      { Update: { TableName: table('LISTING'), Key: { id: boost.listingId }, ConditionExpression: 'ownerId = :owner AND (attribute_not_exists(boostedUntil) OR attribute_type(boostedUntil, :null) OR boostedUntil < :now)',
        UpdateExpression: 'SET boostedUntil = :until, updatedAt = :now', ExpressionAttributeValues: { ':owner': boost.ownerId, ':null': 'NULL', ':now': boost.startsAt, ':until': boost.endsAt } } },
    ] }));
    return true;
  } catch (e) { if (conditional(e)) return false; throw e; }
}
