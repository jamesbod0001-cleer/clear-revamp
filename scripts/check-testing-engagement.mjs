// Synthetic testing-only integration checks. No processor requests, real money or external notifications.
import { readFileSync } from 'node:fs';
import { randomUUID, randomBytes } from 'node:crypto';
import assert from 'node:assert/strict';
import { STSClient, GetCallerIdentityCommand } from '@aws-sdk/client-sts';
import { CognitoIdentityProviderClient, AdminCreateUserCommand, AdminSetUserPasswordCommand, InitiateAuthCommand, AdminDeleteUserCommand } from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient, PutItemCommand, GetItemCommand, DeleteItemCommand, ScanCommand, UpdateItemCommand } from '@aws-sdk/client-dynamodb';
import { marshall, unmarshall } from '@aws-sdk/util-dynamodb';
const region = 'eu-west-1', suffix = '-lcq52hc3hfgvdjlwgrpy4dksay-NONE';
const config = JSON.parse(readFileSync('apps/cleer_admin/amplify_outputs.json', 'utf8'));
assert.equal(config.data.url, 'https://pkwbuyq7nbe3rfqcxm3lhqqtq4.appsync-api.eu-west-1.amazonaws.com/graphql');
const caller = await new STSClient({ region }).send(new GetCallerIdentityCommand({}));
assert.equal(caller.Account, '682718097244');
assert.match(caller.Arn, /:assumed-role\/AWSReservedSSO_amplify-policy_/);
const db = new DynamoDBClient({ region }), cognito = new CognitoIdentityProviderClient({ region });
const run = 'engagement-check-' + randomUUID(), identities = [], ids = new Set(), agreements = [];
const at = new Date().toISOString(), sleep = ms => new Promise(r => setTimeout(r, ms));
const table = name => name + suffix;
const get = async (model, id) => {
  const response = await db.send(new GetItemCommand({ TableName: table(model), Key: marshall({ id }), ConsistentRead: true }));
  return response.Item ? unmarshall(response.Item) : null;
};
const put = async (model, row) => { ids.add(row.id); await db.send(new PutItemCommand({ TableName: table(model), Item: marshall({ ...row, createdAt: at, updatedAt: at, __typename: model }), ConditionExpression: 'attribute_not_exists(id)' })); };
async function identity(role, index) {
  const username = `${run}-${role}`;
  const response = await cognito.send(new AdminCreateUserCommand({ UserPoolId: config.auth.user_pool_id, Username: username, MessageAction: 'SUPPRESS', UserAttributes: [{ Name: 'email', Value: `${username}@example.invalid` }, { Name: 'email_verified', Value: 'true' }] }));
  const sub = response.User.Attributes.find(a => a.Name === 'sub').Value;
  const user = { username, sub }; identities.push(user); ids.add(sub);
  const password = randomBytes(24).toString('base64') + 'aA9!';
  await cognito.send(new AdminSetUserPasswordCommand({ UserPoolId: config.auth.user_pool_id, Username: username, Password: password, Permanent: true }));
  const session = await cognito.send(new InitiateAuthCommand({ ClientId: config.auth.user_pool_client_id, AuthFlow: 'USER_PASSWORD_AUTH', AuthParameters: { USERNAME: username, PASSWORD: password } }));
  assert.ok(session.AuthenticationResult?.IdToken); user.token = session.AuthenticationResult.IdToken;
  await put('User', { id: sub, identityId: sub, firstName: role, lastName: 'Integration', phoneNumber: `+1202555012${index}`, flutterwaveCustomerId: '', kycTier: 'PHONE', lifetimeVolume: 6000, reservedVolume: 0, accountStatus: 'ACTIVE', referralBalance: 0, notificationPreferences: JSON.stringify({ push: false, sms: false, email: false }) });
  return user;
}
function decoded(value) { while (typeof value === 'string') value = JSON.parse(value); return value; }
async function gql(user, query, variables) {
  const response = await fetch(config.data.url, { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: user.token }, body: JSON.stringify({ query, variables }) });
  return response.json();
}
async function write(user, action, input) { return gql(user, 'mutation C($action: String!, $input: AWSJSON!) { clientWrite(action: $action, input: $input) }', { action, input: JSON.stringify(input) }); }
async function until(read, check) { for (let i = 0; i < 20; i++) { const value = await read(); if (check(value)) return value; await sleep(500); } throw new Error('Timed out waiting for committed stream work'); }
try {
  const buyer = await identity('buyer', 0), seller = await identity('seller', 1), outsider = await identity('outsider', 2);
  for (let i = 0; i < 2; i++) {
    const a = { id: `${run}-${i}`, shortCode: randomUUID().slice(0, 8), amount: 3999.99, currency: 'NGN', disbursementType: 'ONE_TIME', category: 'physical_goods', recipientAccountNumber: 'PENDING', recipientBankCode: 'PENDING', description: 'Synthetic no-money acceptance check', initiatorId: buyer.sub, initiatorRole: 'SENDER', senderId: buyer.sub, recipientId: seller.sub, participants: [buyer.sub, seller.sub], status: 'AWAITING_FUNDING' };
    agreements.push(a); await put('Agreement', a);
  }
  const a = agreements[0];
  const context = await write(buyer, 'agreementContext', { ids: [a.id] });
  assert.ok(!context.errors?.length, 'Participant context must be readable: ' + context.errors?.map(e => e.message).join('; '));
  const projected = decoded(context.data.clientWrite)[a.id];
  assert.equal(projected.recipientName, 'seller Integration'); assert.equal(projected.chatAccepted, false); assert.equal(projected.phoneNumber, undefined);
  assert.ok((await write(outsider, 'agreementContext', { ids: [a.id] })).errors?.length);
  console.log('PASS deployed participant-only name projection; unrelated user denied');
  const message = { agreementId: a.id, senderId: buyer.sub, kind: 'TEXT', body: 'Synthetic acceptance check', participants: [buyer.sub, seller.sub] };
  const chat = input => gql(buyer, 'mutation C($input: CreateAgreementMessageInput!) { createAgreementMessage(input: $input) { id } }', { input });
  const locked = await chat(message); assert.ok(locked.errors?.some(e => /CHAT_LOCKED/.test(e.message)), 'Chat must fail closed before acceptance');
  for (const agreement of agreements) await db.send(new UpdateItemCommand({ TableName: table('Agreement'), Key: marshall({ id: agreement.id }), UpdateExpression: 'SET acceptedAt = :at', ExpressionAttributeValues: marshall({ ':at': at }) }));
  const open = await chat(message); assert.ok(open.data?.createAgreementMessage?.id, 'Accepted chat must be writable'); ids.add(open.data.createAgreementMessage.id);
  const altered = await chat({ ...message, participants: [buyer.sub, buyer.sub] }); assert.ok(altered.errors?.length);
  console.log('PASS deployed chat locks until acceptance and rejects substituted participants');
  const configuration = decoded((await gql(buyer, 'query C { publicLookup(kind: "appConfig") }', {})).data.publicLookup);
  const attempts = await Promise.all(agreements.map(agreement => write(buyer, 'startHostedCheckout', { agreementId: agreement.id, redirectUrl: 'https://invalid.example/' })));
  const errors = attempts.map(result => result.errors?.map(e => e.message).join(' ') ?? '');
  if (configuration.hostedCardEnabled) {
    // Redirect validation stops after reservation, before creating a transaction or contacting Flutterwave.
    assert.equal(errors.filter(e => /INVALID_REDIRECT/.test(e)).length, 1);
    assert.equal(errors.filter(e => /LIMIT_EXCEEDED/.test(e)).length, 1);
    const user = await get('User', buyer.sub); assert.equal(user.lifetimeVolume, 6000); assert.equal(user.reservedVolume, 3999.99);
    assert.equal((await get('User', seller.sub)).reservedVolume, 3999.99);
    console.log('PASS real DynamoDB transactions prevent concurrent payments exceeding the account limit');
  } else {
    assert.equal(errors.filter(e => /PAYMENT_METHOD_UNAVAILABLE/.test(e)).length, 2);
    assert.equal((await get('User', buyer.sub)).reservedVolume, 0);
    console.log('PASS unconfigured cards cannot reserve headroom or initiate a payment');
  }
  for (const agreement of agreements) await db.send(new UpdateItemCommand({ TableName: table('Agreement'), Key: marshall({ id: agreement.id }), UpdateExpression: 'SET #s = :s', ExpressionAttributeNames: { '#s': 'status' }, ExpressionAttributeValues: marshall({ ':s': 'CANCELLED' }) }));
  await until(() => get('User', buyer.sub), row => row?.reservedVolume === 0);
  assert.equal((await get('User', buyer.sub)).lifetimeVolume, 6000);
  console.log('PASS unpaid cancellation leaves no reservation and preserves lifetime volume');
  const activityId = `${run}-activity`; await put('Activity', { id: activityId, userId: buyer.sub, type: 'AGREEMENT', heading: 'Synthetic activity', supportingText: 'No money moved', entityId: a.id, isRead: false });
  const details = user => gql(user, 'mutation C($action: String!, $payload: AWSJSON) { growthAction(action: $action, payload: $payload) }', { action: 'activityDetails', payload: JSON.stringify({ id: activityId }) });
  assert.ok((await details(outsider)).errors?.length);
  const result = await details(buyer); assert.ok(!result.errors?.length);
  assert.equal(decoded(result.data.growthAction).agreementId, a.id); assert.equal((await get('Activity', activityId)).isRead, true);
  console.log('PASS deployed activity details enforce ownership, mark read and resolve the agreement');
} catch (error) { console.error('FAIL ' + error.message); process.exitCode = 1; }
finally {
  // Stream processors may still be finishing their synthetic records. Every external notification channel is disabled above.
  await sleep(2500);
  for (const model of ['AgreementMessage', 'Activity', 'StatusHistory', 'VolumeLedger', 'Agreement', 'User']) {
    let cursor;
    do {
      const page = await db.send(new ScanCommand({ TableName: table(model), ExclusiveStartKey: cursor, ProjectionExpression: 'id,agreementId,entityId,userId' }));
      for (const raw of page.Items ?? []) {
        const row = unmarshall(raw);
        if (![row.id, row.agreementId, row.entityId, row.userId].some(value => ids.has(value) || String(value ?? '').startsWith(run))) continue;
        ids.add(row.id); await db.send(new DeleteItemCommand({ TableName: table(model), Key: marshall({ id: row.id }) }));
      }
      cursor = page.LastEvaluatedKey;
    } while (cursor);
  }
  await sleep(2500);
  let cursor;
  do {
    const page = await db.send(new ScanCommand({ TableName: table('LiveChange'), ExclusiveStartKey: cursor, ProjectionExpression: 'id,entityId,agreementId' }));
    for (const raw of page.Items ?? []) { const row = unmarshall(raw); if (ids.has(row.entityId) || String(row.agreementId ?? '').startsWith(run)) await db.send(new DeleteItemCommand({ TableName: table('LiveChange'), Key: marshall({ id: row.id }) })); }
    cursor = page.LastEvaluatedKey;
  } while (cursor);
  for (const user of identities) await cognito.send(new AdminDeleteUserCommand({ UserPoolId: config.auth.user_pool_id, Username: user.username }));
  console.log('Cleanup complete: synthetic identities and records removed; no processor request or money movement');
}
