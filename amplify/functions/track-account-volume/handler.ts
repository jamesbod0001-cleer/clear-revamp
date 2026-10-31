import { DynamoDBStreamHandler } from 'aws-lambda';
import { unmarshall } from '@aws-sdk/util-dynamodb';
import { DynamoDBClient, TransactionCanceledException } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/track-account-volume';
import type { Schema } from '../../data/resource';
import { describeLimit } from '../shared/limits';
import { createActivityRecord } from '../shared/activity.utils';

const logger = new Logger({ serviceName: 'track-account-volume' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const PRE_FUNDING = new Set(['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING']);

/**
 * Agreement stream.
 *  1. Server-side limit guard: a new/joined agreement that would push either party past their tier is REJECTED
 *     before any money moves (refund is skipped by process-refund because it was never funded).
 *  2. On first transition into FUNDED, atomically adds the amount to both parties' lifetimeVolume (idempotent).
 */
export const handler: DynamoDBStreamHandler = async (event) => {
  const failures: { itemIdentifier: string }[] = [];
  for (const rec of event.Records) {
    try {
      const n = unmarshall(rec.dynamodb?.NewImage as any);
      const o = rec.dynamodb?.OldImage ? unmarshall(rec.dynamodb.OldImage as any) : null;

      // 0. Promo (first-free / win-back / exit offer). Applied server-side on create: the buyer's soonest-expiring
      //    valid promo (or the promoId the client sent, if valid) waives the Cleer fee once. Never trusts the client total.
      if (!o && n.senderId) {
        const now = new Date().toISOString();
        const valid = (x: any) => x && x.userId === n.senderId && (x.usesLeft ?? 0) > 0 && (!x.expiresAt || x.expiresAt > now) && n.amount <= x.maxAmount;
        let promo: any = n.promoId ? (await client.models.Promo.get({ id: n.promoId })).data : null;
        if (!valid(promo)) {
          const { data: list } = await client.models.Promo.promosByUser({ userId: n.senderId });
          promo = list.filter(valid).sort((x, y) => (x.expiresAt ?? '9').localeCompare(y.expiresAt ?? '9'))[0] ?? null;
        }
        if (promo) {
          await client.models.Promo.update({ id: promo.id, usesLeft: (promo.usesLeft ?? 1) - 1 });
          await client.models.Agreement.update({ id: n.id, promoId: promo.id, feeWaived: true });
        } else if (n.promoId || n.feeWaived) {
          await client.models.Agreement.update({ id: n.id, promoId: null, feeWaived: false });
        }
      }

      // 1. Guard — when a party is added or the agreement is created
      const partiesChanged = !o || o.senderId !== n.senderId || o.recipientId !== n.recipientId || o.amount !== n.amount;
      if (PRE_FUNDING.has(n.status) && partiesChanged) {
        for (const uid of [n.senderId, n.recipientId].filter(Boolean)) {
          const { data: u } = await client.models.User.get({ id: uid });
          if (!u) continue;
          const d = describeLimit(u);
          if (n.amount > d.remaining) {
            logger.warn('Limit exceeded → rejecting', { agreementId: n.id, uid, tier: d.tier });
            await client.models.Agreement.update({ id: n.id, status: 'REJECTED', statusReason: `LIMIT_EXCEEDED:${uid}`, lastUpdatedBy: 'LIMIT_GUARD' });
            await createActivityRecord(client, uid, 'AGREEMENT', 'Account limit reached',
              d.tier === 'PHONE' ? 'Unverified accounts can transact up to ₦10,000 in total. Verify your NIN to raise your limit to ₦1,000,000.'
                : d.tier === 'NIN' ? 'Your account limit is ₦1,000,000. Verify your business (CAC) to raise it to ₦20,000,000.'
                : 'This agreement is above your account limit. Contact support.', n.id);
            break;
          }
        }
        continue;
      }

      // 2. Volume
      if (n.status === 'FUNDED' && o?.status !== 'FUNDED') {
        if (n.paymentLinkId) { const { data: l } = await client.models.PaymentLink.get({ id: n.paymentLinkId }); if (l) await client.models.PaymentLink.update({ id: l.id, paidCount: (l.paidCount ?? 0) + 1 }); }
        if (n.storefrontListingId) { /* soldCount is counted on RELEASED in log-agreement-status */ }
        for (const uid of [n.senderId, n.recipientId].filter(Boolean)) {
          try {
            await ddb.send(new TransactWriteCommand({ TransactItems: [
              { Put: { TableName: process.env.VOLUME_TABLE_NAME!, Item: { id: `${n.id}#${uid}`, userId: uid, agreementId: n.id, amount: n.amount, createdAt: new Date().toISOString(), __typename: 'VolumeLedger', updatedAt: new Date().toISOString() }, ConditionExpression: 'attribute_not_exists(id)' } },
              { Update: { TableName: process.env.USER_TABLE_NAME!, Key: { id: uid }, UpdateExpression: 'ADD lifetimeVolume :a', ExpressionAttributeValues: { ':a': n.amount } } },
            ] }));
          } catch (e) {
            if (e instanceof TransactionCanceledException) continue; // already counted
            throw e;
          }
        }
      }
    } catch (error) {
      logger.error('record failed', { error });
      if (rec.dynamodb?.SequenceNumber) failures.push({ itemIdentifier: rec.dynamodb.SequenceNumber });
    }
  }
  return { batchItemFailures: failures };
};
