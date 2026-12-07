import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { nativeEmailSignup } from '../shared/native-email-signup';
import { buildClient, CommitmentPolicy, KmsKeyringNode } from '@aws-crypto/client-node';
import { emailSignup, type EmailSignupDeps, type EmailSignupPayload, type EmailSignupSession } from '../shared/email-signup';

const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}), { marshallOptions: { removeUndefinedValues: true } });
const cognito = new CognitoIdentityProviderClient({});
const crypto = buildClient(CommitmentPolicy.REQUIRE_ENCRYPT_ALLOW_DECRYPT);
const table = () => process.env.EMAIL_SIGNUP_TABLE!;
const pool = () => process.env.EMAIL_SIGNUP_POOL_ID!;
const keyring = () => new KmsKeyringNode({ generatorKeyId: process.env.EMAIL_SIGNUP_KEY_ARN! });

const denied = (code: string): never => { throw new Error(code); };
const native = nativeEmailSignup(cognito, pool, () => process.env.EMAIL_SIGNUP_CLIENT_ID!);
const deps: EmailSignupDeps = {
  ...native,
  now: () => Date.now(),
  get: async id => (await ddb.send(new GetCommand({ TableName: table(), Key: { id }, ConsistentRead: true }))).Item as EmailSignupSession | undefined,
  create: async row => { await ddb.send(new PutCommand({ TableName: table(), Item: row, ConditionExpression: 'attribute_not_exists(id)' })); },
  save: async (before, patch) => {
    const after = { ...before, ...patch, revision: before.revision + 1 };
    await ddb.send(new PutCommand({ TableName: table(), Item: after, ConditionExpression: 'revision = :revision', ExpressionAttributeValues: { ':revision': before.revision } }));
    return after;
  },
  reserve: async budgets => {
    const now = Math.floor(Date.now() / 1000);
    await ddb.send(new TransactWriteCommand({ TransactItems: budgets.map(b => ({ Update: {
      TableName: table(), Key: { id: `RATE#${b.key}#${Math.floor(now / b.seconds)}` },
      UpdateExpression: 'SET expiresAt = :ttl ADD #count :one',
      ConditionExpression: 'attribute_not_exists(#count) OR #count < :limit', ExpressionAttributeNames: { '#count': 'count' },
      ExpressionAttributeValues: { ':ttl': (Math.floor(now / b.seconds) + 1) * b.seconds + 3600, ':one': 1, ':limit': b.limit },
    } })) }));
  },
  seal: async (payload, id) => {
    const { result } = await crypto.encrypt(keyring(), JSON.stringify(payload), { encryptionContext: { purpose: 'cleer-email-signup-v1', session: id, pool: pool() } });
    return result.toString('base64');
  },
  open: async (cipher, id) => {
    const { plaintext, messageHeader } = await crypto.decrypt(keyring(), Buffer.from(cipher, 'base64'));
    const c = messageHeader.encryptionContext;
    if (c.purpose !== 'cleer-email-signup-v1' || c.session !== id || c.pool !== pool()) denied('SIGNUP_SESSION_EXPIRED');
    return JSON.parse(plaintext.toString()) as EmailSignupPayload;
  },

};
export async function runEmailSignup(action: string, input: unknown, ip: string, contactTaken?: EmailSignupDeps['contactTaken']) {
  if (process.env.EMAIL_SIGNUP_ENABLED !== 'true') denied('SIGNUP_EMAIL_UNAVAILABLE');
  try { return await emailSignup({ ...deps, contactTaken }, action, input, ip); }
  catch (e: any) {
    const code = e.name === 'TransactionCanceledException' ? 'SIGNUP_RATE_LIMITED' : e.name === 'ConditionalCheckFailedException' ? 'SIGNUP_REQUEST_IN_PROGRESS' : ['CodeMismatchException', 'ExpiredCodeException', 'AliasExistsException', 'LimitExceededException', 'TooManyRequestsException', 'CodeDeliveryFailureException'].includes(e.name) ? e.name : /^SIGNUP_[A-Z_]+$/.test(e.message) ? e.message : 'SIGNUP_EMAIL_UNAVAILABLE';
    // No SDK exception bodies, addresses, passwords, tokens or codes in logs/errors.
    throw new Error(`${code}|${code}`);
  }
}
export async function cleanupEmailSignup(records: any[]) {
  const { unmarshall } = await import('@aws-sdk/util-dynamodb');
  for (const record of records) {
    if (record.eventName !== 'REMOVE' || record.userIdentity?.type !== 'Service' || record.userIdentity?.principalId !== 'dynamodb.amazonaws.com' || !record.dynamodb?.OldImage) continue;
    const row = unmarshall(record.dynamodb.OldImage) as EmailSignupSession;
    if (!row.id?.startsWith('EMAIL#') || !row.cipher || row.expiresAt * 1000 > Date.now() || row.state === 'COMPLETE') continue;
    const p = await deps.open(row.cipher, row.id);
    if (!/^email-[a-f0-9-]{36}$/.test(p.username)) continue;
    await native.cleanup(p);
  }
}
