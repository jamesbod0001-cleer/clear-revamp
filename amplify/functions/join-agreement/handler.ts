import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/join-agreement';
import type { Schema } from '../../data/resource';
import { assertWithinLimit } from '../shared/limits';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

/**
 * v5 full replacement (v3 link security + original payout/milestone linking + account-limit check).
 * Errors are "CODE|message"; the app's LinkLockedView maps the codes.
 */
const err = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };

export const handler: Schema['joinAgreement']['functionHandler'] = async (event) => {
  const { shortCode } = event.arguments;
  const identity = event.identity as any;
  const callerId: string | undefined = identity?.sub;
  const callerPhone: string | undefined = identity?.claims?.phone_number; // Cognito-verified E.164
  if (!callerId) err('UNAUTHORIZED', 'Please sign in again.');

  const { data: rows } = await client.models.Agreement.listAgreementByShortCode({ shortCode });
  const item = rows?.[0];
  if (!item) err('LINK_UNAVAILABLE', 'This link is not available.');

  const participants = item!.participants ?? [];
  const isCallerSender = item!.initiatorRole === 'RECIPIENT';
  const isCallerRecipient = item!.initiatorRole === 'SENDER';

  const ensurePayoutDestinationUser = async () => {
    if (!isCallerRecipient || !item!.recipientAccountNumber || !item!.recipientBankCode) return;
    try {
      const { data: d } = await client.models.PayoutDestination.get({ accountNumber: item!.recipientAccountNumber, bankCode: item!.recipientBankCode });
      if (d && d.userId !== callerId) await client.models.PayoutDestination.update({ accountNumber: item!.recipientAccountNumber, bankCode: item!.recipientBankCode, userId: callerId });
    } catch (e) { console.error('PayoutDestination link failed', e); }
  };

  if (participants.includes(callerId!)) { await ensurePayoutDestinationUser(); return item!.id; } // idempotent

  const log = (type: 'ACCEPTED' | 'BLOCKED_WRONG_NUMBER' | 'EXPIRED_ATTEMPT') =>
    client.models.LinkEvent.create({ agreementId: item!.id, type, actorId: callerId, participants, createdAt: new Date().toISOString() });

  if (item!.linkRevokedAt || (item!.linkExpiresAt && new Date(item!.linkExpiresAt) < new Date())) { await log('EXPIRED_ATTEMPT'); err('LINK_EXPIRED', 'This link has expired. Ask for a new one.'); }
  if (!['AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(item!.status ?? '')) err('LINK_UNAVAILABLE', 'This agreement is no longer open.');
  if (item!.initiatorId === callerId) err('CANNOT_JOIN_OWN_AGREEMENT', 'You created this agreement.');
  if (item!.linkLocked && item!.invitedPhone && (!callerPhone || callerPhone !== item!.invitedPhone)) { await log('BLOCKED_WRONG_NUMBER'); err('LINK_LOCKED_TO_OTHER_NUMBER', 'This link was sent to a different phone number.'); }
  if (item!.linkSingleUse && participants.length >= 2) err('LINK_ALREADY_USED', 'Someone already accepted this link.');

  // v5 — account limit (₦10k / ₦1m / ₦20m lifetime). Throws LIMIT_EXCEEDED|… for the app's limit sheet.
  await assertWithinLimit(client, callerId!, item!.amount);

  const { errors } = await client.models.Agreement.update(
    { id: item!.id, participants: [...participants, callerId!], lastUpdatedBy: callerId, ...(isCallerSender ? { senderId: callerId } : {}), ...(isCallerRecipient ? { recipientId: callerId } : {}) },
    // Optimistic concurrency: fail if someone joined in between.
    { condition: { participants: { size: { eq: participants.length } } } } as any,
  );
  if (errors?.length) err('LINK_ALREADY_USED', 'Someone already accepted this link.');
  await log('ACCEPTED');
  await ensurePayoutDestinationUser();

  if (item!.disbursementType === 'MILESTONES') {
    const { data: ms } = await client.models.Milestone.list({ filter: { agreementId: { eq: item!.id } } });
    await Promise.all(ms.map(m => (m.participants ?? []).includes(callerId!) ? null : client.models.Milestone.update({ id: m.id, participants: [...(m.participants ?? []), callerId!] })));
  }
  return item!.id;
};
