import { DynamoDBStreamHandler } from 'aws-lambda';
import { unmarshall } from '@aws-sdk/util-dynamodb';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/log-money-status';
import type { Schema } from '../../data/resource';
import { logStatusChange, logger } from '../shared/status.utils';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

type MoneyEntity = 'TRANSACTION' | 'PAYOUT' | 'REFUND';

function entityTypeOf(item: Record<string, any>): MoneyEntity {
  if (typeof item.transactionId === 'string' && typeof item.chargeId === 'string') return 'REFUND';
  if (typeof item.paymentMethodType === 'string') return 'TRANSACTION';
  if (typeof item.recipientAccountNumber === 'string' && typeof item.reference === 'string') return 'PAYOUT';
  throw new Error('Unrecognized money status record');
}

async function participantsOf(item: Record<string, any>): Promise<string[]> {
  if (Array.isArray(item.participants) && item.participants.some((id: unknown) => typeof id === 'string' && id.trim())) {
    return item.participants.filter((id: unknown): id is string => typeof id === 'string' && !!id.trim());
  }
  if (typeof item.agreementId !== 'string') throw new Error('Money status record has no agreement link');
  const { data: agreement, errors } = await client.models.Agreement.get({ id: item.agreementId });
  if (errors?.length || !agreement?.participants?.length) throw new Error('Money status agreement participants are unavailable');
  return agreement.participants.filter((id: string) => typeof id === 'string' && !!id.trim());
}

export const handler: DynamoDBStreamHandler = async (event) => {
  const batchItemFailures: { itemIdentifier: string }[] = [];
  for (const record of event.Records) {
    try {
      if (!record.dynamodb?.NewImage) continue;
      const current = unmarshall(record.dynamodb.NewImage as any);
      const previous = record.dynamodb.OldImage ? unmarshall(record.dynamodb.OldImage as any) : null;
      if (previous?.status === current.status) continue;
      if (typeof current.status !== 'string') throw new Error('Money status record has no status');

      const entityType = entityTypeOf(current);
      const participants = await participantsOf(current);
      if (typeof record.eventID !== 'string' || !record.eventID) throw new Error('Money status event has no event ID');
      const changedBy = typeof current.lastUpdatedBy === 'string' && current.lastUpdatedBy.trim()
        ? current.lastUpdatedBy
        : entityType === 'TRANSACTION' && !previous && typeof current.owner === 'string'
          ? current.owner
          : 'SYSTEM';

      await logStatusChange(client, current.id, entityType, 'CORE_STATUS', previous?.status ?? null,
        current.status, changedBy, participants, `MONEY_STATUS_${record.eventID}`);
    } catch (error) {
      logger.error('Error processing money status record', { error, recordId: record.eventID });
      if (!record.dynamodb?.SequenceNumber) throw error instanceof Error ? error : new Error('Money records require retry');
      batchItemFailures.push({ itemIdentifier: record.dynamodb.SequenceNumber });
    }
  }
  return { batchItemFailures };
};
