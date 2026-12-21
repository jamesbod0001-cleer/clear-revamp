import { projectOverview } from '../shared/overview-rollup';
import { recordFeed } from '../shared/overview-feed';
import type { DynamoDBStreamHandler } from 'aws-lambda';
import { unmarshall } from '@aws-sdk/util-dynamodb';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/publish-live-change';
import type { Schema } from '../../data/resource';
import { liveChange, publishChange } from '../shared/live-change';
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
export const handler: DynamoDBStreamHandler = async event => {
  const kinds = JSON.parse(process.env.SYNC_TABLE_KINDS ?? '{}');
  for (const record of event.Records) {
    const kind = kinds[record.eventSourceARN?.split('/')[1] ?? ''];
    if (!kind || !record.dynamodb) continue;
    const current = record.dynamodb.NewImage ? unmarshall(record.dynamodb.NewImage as any) : {};
    const previous = record.dynamodb.OldImage ? unmarshall(record.dynamodb.OldImage as any) : {};
    await projectOverview(kind, current, previous, record.dynamodb.SequenceNumber, record.eventSourceARN);
    // Admin-Overview live activity line (no personal data); same stream record → same line.
    await recordFeed(kind, current, previous, record.eventID!, Number(record.dynamodb.ApproximateCreationDateTime));
    await publishChange(client, await liveChange(client, kind, current, previous, record.eventID!));
  }
};
