import { DynamoDBStreamHandler } from 'aws-lambda';
import { unmarshall } from '@aws-sdk/util-dynamodb';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/track-account-volume';
import type { Schema } from '../../data/resource';

const logger = new Logger({ serviceName: 'track-account-volume' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
import { updateVolume } from '../shared/volume-reservations';
const PRE_FUNDING = new Set(['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING']);

/** Settle the pre-payment reservation once when FUNDED; release unpaid terminal holds.
 * Limit admission is synchronous and atomic in payment-eligibility, before contacting the processor.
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

      if (['CANCELLED', 'REJECTED'].includes(n.status) && PRE_FUNDING.has(o?.status)) await updateVolume(n, 'release');

      // 2. Volume
      if (n.status === 'FUNDED' && o?.status !== 'FUNDED') {
        if (n.paymentLinkId) { const { data: l } = await client.models.PaymentLink.get({ id: n.paymentLinkId }); if (l) await client.models.PaymentLink.update({ id: l.id, paidCount: (l.paidCount ?? 0) + 1 }); }
        if (n.storefrontListingId) { /* soldCount is counted on RELEASED in log-agreement-status */ }
        await updateVolume(n, 'count');
      }
    } catch (error) {
      logger.error('record failed', { error });
      if (rec.dynamodb?.SequenceNumber) failures.push({ itemIdentifier: rec.dynamodb.SequenceNumber });
    }
  }
  return { batchItemFailures: failures };
};
