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
import { refusePromoOnCreate } from '../shared/promo-use';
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

      // 0. Fee waivers are retired: a promo the app still sends on create is taken off, never applied.
      if (!o) await refusePromoOnCreate(client, n);

      if (['CANCELLED', 'REJECTED'].includes(n.status) && PRE_FUNDING.has(o?.status)) {
        await updateVolume(n, 'release');
      }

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
