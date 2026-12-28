import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand } from '@aws-sdk/lib-dynamodb';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { S3Client, GetObjectCommand, PutObjectCommand } from '@aws-sdk/client-s3';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/verify-identity';
import type { Schema } from '../../data/resource';
import { caller, fail } from '../shared/auth.utils';
import { getIdentityProvider } from '../shared/providers/identity-provider';
import { verifyIdentityRequest } from '../shared/identity-verification-flow';
import { previewIdentityRequest } from '../shared/identity-preview';
import { settleNumberMove } from '../shared/number-recovery';
import { proveByFace, proveForBankChange } from '../shared/takeover-lock';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';

const logger = new Logger({ serviceName: 'verify-identity' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const s3 = new S3Client({});
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const cognito = new CognitoIdentityProviderClient({});

/** Where the WhatsApp ID page puts a selfie for an account that has never signed in to the app. */
export const waSelfiePrefix = (sub: string) => `kyc/wa/${sub}/`;

/**
 * A trusted call from the WhatsApp assistant (the ID page, shared/wa-bot/id-page.ts): a direct Lambda invocation, which
 * only that function's role may make. AppSync events always carry `info` and `identity`, so a customer can never
 * shape one of these; anything that looks like both is refused.
 */
type WaIdEvent = { waIdentity: { sub: string; nin: string; idType?: string; selfieKey: string } };
const trusted = (event: any): WaIdEvent['waIdentity'] | null => {
  const w = event?.waIdentity;
  if (!w) return null;
  if (event.info || event.identity || event.arguments || event.fieldName) throw new Error('NOT_ALLOWED|Not available.');
  if (typeof w.sub !== 'string' || !/^[A-Za-z0-9-]{8,64}$/.test(w.sub) || typeof w.nin !== 'string' || typeof w.selfieKey !== 'string') throw new Error('NOT_ALLOWED|Not available.');
  return w;
};

export const handler = async (event: any) => {
  const wa = trusted(event);
  const { sub } = wa ? { sub: wa.sub } : caller(event);
  if (wa) event = { arguments: { nin: wa.nin, idType: wa.idType === 'BVN' ? 'BVN' : 'NIN', selfieKey: wa.selfieKey } };
  const readSelfie = async (key: string) => {
    const obj = await s3.send(new GetObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key }));
    if (!obj.Body || (obj.ContentLength ?? 0) > 5 * 1024 * 1024) fail('IDENTITY_BAD_INPUT', 'Take a smaller, clear selfie and try again.');
    return Buffer.from(await obj.Body.transformToByteArray());
  };
  // "Is this you?" before the selfie: a masked lookup only (shared/identity-preview.ts). App callers only.
  if (!wa && event.fieldName === 'previewIdentity') {
    return previewIdentityRequest(client, sub, event.arguments, {
      pepper: env.NIN_PEPPER, previousPepper: process.env.NIN_PEPPER_PREVIOUS, provider: getIdentityProvider,
      store: db, table: process.env.ACCOUNT_SECURITY_TABLE,
      alert: (code, status, detail) => logger.error(code, { status, detail }),
    });
  }
  // Someone locked out after a bank change from a new phone proves who they are with the account's own ID and a selfie.
  if (event.arguments.purpose === 'UNLOCK') {
    return proveByFace(client, sub, event.arguments, { pepper: env.NIN_PEPPER, previousPepper: process.env.NIN_PEPPER_PREVIOUS, readSelfie, provider: getIdentityProvider });
  }
  // A payout bank change from a phone the server can't identify waits for the same proof (takeover-lock.ts). App callers only.
  if (!wa && event.arguments.purpose === 'BANK_CHANGE') {
    return proveForBankChange(client, sub, event.arguments, { pepper: env.NIN_PEPPER, previousPepper: process.env.NIN_PEPPER_PREVIOUS, readSelfie, provider: getIdentityProvider });
  }
  const result = await verifyIdentityRequest(client, sub, event.arguments, {
    pepper: env.NIN_PEPPER,
    previousPepper: process.env.NIN_PEPPER_PREVIOUS,
    readSelfie,
    savePhoto: async (key, jpeg) => { await s3.send(new PutObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key, Body: jpeg, ContentType: 'image/jpeg' })); },
    readOutcome: async id => (await db.send(new GetCommand({
      TableName: process.env.IDENTITY_VERIFICATION_TABLE_NAME!, Key: { id }, ConsistentRead: true,
    }))).Item,
    provider: getIdentityProvider,
    ...(wa ? { selfiePrefix: waSelfiePrefix(sub) } : {}),
    alert: (code, status, detail) => logger.error(code, { status, detail }),
  });
  // Someone who started fresh on a number another account used takes that number over once their own ID is verified.
  if (result.status === 'VERIFIED') {
    try { await settleNumberMove(client, sub, cognito); } catch (error) { logger.error('NUMBER_MOVE_FAILED', { name: (error as Error)?.name }); }
  }
  return result;
};
