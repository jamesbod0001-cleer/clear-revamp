import { DynamoDBStreamHandler } from 'aws-lambda';
import { unmarshall } from '@aws-sdk/util-dynamodb';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/scan-chat-message';
import type { Schema } from '../../data/resource';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const RULES: [string, RegExp][] = [
  ['ACCOUNT_NUMBER', /\b\d{10}\b/],
  ['PAY_DIRECT', /\b(pay|send|transfer)\b.{0,25}\b(direct(ly)?|outside|my account|opay|palmpay|moniepoint|kuda)\b|\b(outside|off)\s+cleer\b/i],
  ['PHONE_NUMBER', /(\+?234|0)[789][01]\d{8}\b/],
  ['EXTERNAL_LINK', /https?:\/\/(?!([a-z0-9-]+\.)?cleer\.ng)/i],
];
const WARN: Record<string, string> = {
  ACCOUNT_NUMBER: 'This message contains what looks like a bank account number. Never pay outside Cleer — your money is only protected in escrow.',
  PAY_DIRECT: 'Someone suggested paying outside Cleer. Payments made outside Cleer are not protected and can’t be refunded.',
  PHONE_NUMBER: 'Keep the conversation here so it can be used as evidence if something goes wrong.',
  EXTERNAL_LINK: 'Be careful with links. Cleer will never ask you to pay or log in on another website.',
};

/** AgreementMessage stream: flags off-platform payment attempts and posts a WARNING visible to both sides. */
export const handler: DynamoDBStreamHandler = async (event) => {
  for (const rec of event.Records) {
    if (rec.eventName !== 'INSERT') continue;
    const m = unmarshall(rec.dynamodb?.NewImage as any);
    if (m.kind !== 'TEXT' || !m.body) continue;
    const hit = RULES.find(([, re]) => re.test(m.body));
    if (!hit) continue;
    await client.models.AgreementMessage.update({ id: m.id, flagged: true, flagReason: hit[0] });
    await client.models.AgreementMessage.create({ agreementId: m.agreementId, senderId: 'SYSTEM', kind: 'WARNING', body: WARN[hit[0]], participants: m.participants, createdAt: new Date().toISOString() });
    if (hit[0] === 'PAY_DIRECT' || hit[0] === 'ACCOUNT_NUMBER')
      await client.models.ExceptionCase.create({ kind: 'SUSPICIOUS_LINK', severity: 'MEDIUM', status: 'OPEN', agreementId: m.agreementId, userId: m.senderId, summary: `Chat flagged: ${hit[0]}`, suggestedAction: 'Review chat; warn or restrict sender if repeated', createdAt: new Date().toISOString() });
  }
};
