import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';

const dynamo = DynamoDBDocumentClient.from(new DynamoDBClient({}), { marshallOptions: { removeUndefinedValues: true } });

/** Commit the ownership claims and verified evidence together. Account tier is projected from the saved evidence. */
export async function commitVerifiedIdentity(client: any, claims: string[], row: Record<string, any>, fromReview = false) {
  const claimTable = process.env.IDENTITY_CLAIM_TABLE_NAME;
  const evidenceTable = process.env.IDENTITY_VERIFICATION_TABLE_NAME;
  if (!claimTable || !evidenceTable) {
    if (!client.identityCommit) throw new Error('Identity transaction is unavailable');
    return client.identityCommit(claims, row, fromReview);
  }

  const now = new Date().toISOString();
  const writes = [...new Set(claims)].map(id => ({ Update: {
    TableName: claimTable, Key: { id },
    UpdateExpression: 'SET userId = :owner, createdAt = if_not_exists(createdAt, :now), updatedAt = :now, #type = :type',
    ConditionExpression: 'attribute_not_exists(id) OR userId = :owner',
    ExpressionAttributeNames: { '#type': '__typename' },
    ExpressionAttributeValues: { ':owner': row.userId, ':now': now, ':type': 'IdentityClaim' },
  } }));
  const evidence = fromReview ? { Update: {
    TableName: evidenceTable, Key: { id: row.id },
    UpdateExpression: 'SET #status = :verified, reviewedById = :reviewer, reviewNote = :note, updatedAt = :now',
    ConditionExpression: '#status = :review AND userId = :owner',
    ExpressionAttributeNames: { '#status': 'status' },
    ExpressionAttributeValues: { ':verified': 'VERIFIED', ':review': 'MANUAL_REVIEW', ':owner': row.userId,
      ':reviewer': row.reviewedById, ':note': row.reviewNote ?? null, ':now': now },
  } } : { Put: {
    TableName: evidenceTable, Item: { ...row, status: 'VERIFIED', updatedAt: now, __typename: 'IdentityVerification' },
    ConditionExpression: 'attribute_not_exists(id)',
  } };
  try {
    await dynamo.send(new TransactWriteCommand({ TransactItems: [...writes, evidence] }));
    return true;
  } catch (error: any) {
    if (error.name === 'TransactionCanceledException' &&
        error.CancellationReasons?.some((reason: any) => reason.Code === 'ConditionalCheckFailed') &&
        error.CancellationReasons.every((reason: any) => ['None', 'ConditionalCheckFailed'].includes(reason.Code))) return false;
    throw error;
  }
}
