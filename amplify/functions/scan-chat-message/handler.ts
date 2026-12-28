import { DynamoDBStreamHandler } from 'aws-lambda';
import { unmarshall } from '@aws-sdk/util-dynamodb';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/scan-chat-message';
import type { Schema } from '../../data/resource';
import { CHAT_WARNINGS, scanChatMessage } from '../shared/chat-scan';
import { dropBlockedMessage } from '../shared/blocks';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

/** AgreementMessage stream: flags off-platform payment attempts and posts a WARNING visible to both sides. */
export const handler: DynamoDBStreamHandler = async (event) => {
  for (const rec of event.Records) {
    if (rec.eventName !== 'INSERT') continue;
    const m = unmarshall(rec.dynamodb?.NewImage as any);
    if (await dropBlockedMessage(client, m as any).catch(() => false)) continue;
    // A photo's caption is read like any message: "pay me directly" under a picture is the same scam.
    if (!['TEXT', 'PHOTO'].includes(m.kind) || !m.body) continue;
    const hit = scanChatMessage(String(m.body));
    if (!hit) continue;
    await client.models.AgreementMessage.update({ id: m.id, flagged: true, flagReason: hit.flag });
    await client.models.AgreementMessage.create({ agreementId: m.agreementId, senderId: 'SYSTEM', kind: 'WARNING', body: CHAT_WARNINGS[hit.flag],
      flagReason: hit.flag, aboutUserId: m.senderId, participants: m.participants, createdAt: new Date().toISOString() });
    if (hit.review)
      await client.models.ExceptionCase.create({ kind: 'SUSPICIOUS_LINK', severity: 'MEDIUM', status: 'OPEN', agreementId: m.agreementId, userId: m.senderId, summary: `Chat flagged: ${hit.flag}`, suggestedAction: 'Review chat; warn or restrict sender if repeated', createdAt: new Date().toISOString() });
  }
};
