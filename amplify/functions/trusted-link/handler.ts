import { createHash, randomInt } from 'node:crypto';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/trusted-link';
import type { Schema } from '../../data/resource';
import { createActivityRecord } from '../shared/activity.utils';
import { appendDeliveryEvent } from '../shared/proof-chain';
import { startInspection } from '../shared/inspection';
import { moveAgreement } from '../shared/agreement-state';
import { setHandoverCode } from '../shared/handover-code';
import { holdRelease } from '../shared/dispute-holds';

const logger = new Logger({ serviceName: 'trusted-link' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const fail = (code: string, msg = code): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };
const sha = (s: string) => createHash('sha256').update(s).digest('hex');
const CHECKS = ['match', 'works', 'damage'];

/**
 * F6 · trustedLinkAction(token, action, payload) — public (API key) for the trusted person's SMS page /t/:token.
 *  view · check {key, on} · revealCode · approve · report {reason, photoKeys[]}
 * Never returns the owner's bank, balance or other agreements. Every action is logged on the proof chain.
 * WAF: same rate rule as publicLookup (100 req / 5 min / IP).
 */
export const handler: Schema['trustedLinkAction']['functionHandler'] = async (event) => {
  const token = String(event.arguments.token ?? '');
  if (token.length < 16) fail('NOT_FOUND', 'This link isn’t valid.');
  const p = typeof event.arguments.payload === 'string' ? JSON.parse(event.arguments.payload) : (event.arguments.payload ?? {});
  const { data: found } = await client.models.TrustedPerson.trustedPersonByToken({ tokenHash: sha(token) });
  const tp = found[0];
  if (!tp || tp.status === 'REVOKED') fail('NOT_FOUND', 'This link isn’t valid any more.');
  if (Date.parse(tp!.linkExpiresAt) < Date.now()) { await client.models.TrustedPerson.update({ id: tp!.id, status: 'EXPIRED' }); fail('EXPIRED', 'This link has expired.'); }
  const { data: ag } = await client.models.Agreement.get({ id: tp!.agreementId });
  if (!ag || ag.trustedPersonId !== tp!.id) fail('NOT_FOUND', 'This delivery is no longer linked to you.');
  const done = ['APPROVED', 'REPORTED'].includes(tp!.status!);
  const now = new Date().toISOString();

  const view = async () => {
    const [{ data: owner }, { data: seller }] = await Promise.all([client.models.User.get({ id: tp!.ownerId }), ag!.recipientId ? client.models.User.get({ id: ag!.recipientId }) : Promise.resolve({ data: null })]);
    const handoverCode = tp!.codeRevealedAt ? (tp as any).handoverCode ?? null : null;
    return {
      firstName: tp!.name.split(' ')[0], ownerFirstName: owner?.firstName ?? '', item: ag!.description, sellerFirstName: (seller as any)?.firstName ?? '',
      amount: ag!.amount, status: tp!.status, canReport: tp!.canReport, canRelease: tp!.canRelease, checks: tp!.checks ?? [], handoverCode, expiresAt: tp!.linkExpiresAt,
    };
  };

  switch (event.arguments.action) {
    case 'view':
      if (tp!.status === 'INVITED') await client.models.TrustedPerson.update({ id: tp!.id, status: 'OPENED' });
      return JSON.stringify(await view());
    case 'check': {
      if (done) fail('DONE', 'You’ve already finished this delivery.');
      const key = String(p.key);
      if (!CHECKS.includes(key)) fail('BAD_CHECK');
      const set = new Set(tp!.checks ?? []);
      p.on ? set.add(key) : set.delete(key);
      await client.models.TrustedPerson.update({ id: tp!.id, checks: [...set] });
      tp!.checks = [...set];
      return JSON.stringify(await view());
    }
    case 'revealCode': {
      if ((tp!.checks ?? []).length < CHECKS.length) fail('CHECK_FIRST', 'Tick all 3 checks before you show the code.');
      if (!tp!.codeRevealedAt) {
        // Issue a fresh handover code for the trusted person (replaces the buyer's code on the shipment).
        const code = String(randomInt(0, 1_000_000)).padStart(6, '0');
        // Stored where checkHandoverCode reads it (keyed, attempt-counted); a legacy hash on the shipment is ignored once this row exists.
        if (ag!.activeShipmentId) {
          const key = process.env.HANDOVER_CODE_KEY;
          if (!key) fail('UNAVAILABLE', 'Handover codes are unavailable. Try again shortly.');
          await setHandoverCode(client, ag!.activeShipmentId, code, key!);
          await client.models.Shipment.update({ id: ag!.activeShipmentId, handoverCodeHash: null, handoverCodeExpiresAt: tp!.linkExpiresAt });
        }
        await client.models.TrustedPerson.update({ id: tp!.id, codeRevealedAt: now, handoverCode: code } as any);
        (tp as any).handoverCode = code;
        tp!.codeRevealedAt = now;
      }
      return JSON.stringify(await view());
    }
    case 'approve': {
      if (done) return JSON.stringify(await view());
      if (!tp!.codeRevealedAt) fail('CODE_FIRST', 'Check the item and show the code to the rider first.');
      if (!['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(ag!.status!)) fail('NOT_ACTIVE', 'This delivery can no longer be approved.');
      await client.models.TrustedPerson.update({ id: tp!.id, status: 'APPROVED', actedAt: now });
      if (ag!.activeShipmentId) {
        const { data: s } = await client.models.Shipment.get({ id: ag!.activeShipmentId });
        if (s && !['CANCELLED', 'FAILED', 'CONFIRMED'].includes(s.status!)) {
          // The handover happened: record it so delivery (and any rider fee) is complete.
          await client.models.Shipment.update({ id: s.id, status: 'CONFIRMED', confirmedAt: now, ...(s.deliveredAt ? {} : { deliveredAt: now }) });
          await appendDeliveryEvent(client, s, { type: 'BUYER_CONFIRMED', source: 'TRUSTED_PERSON', actorId: `TRUSTED:${tp!.id}`, note: `Checked by ${tp!.name}` });
        }
      }
      // A trusted person can release, but never past a risk, admin or delivery-issue hold.
      if (tp!.canRelease && (ag!.autoReleaseBlocked || ag!.payoutHold)) {
        if (ag!.status !== 'READY_FOR_RELEASE') await startInspection(client, ag, `TRUSTED:${tp!.id}`);
        await createActivityRecord(client, tp!.ownerId, 'DELIVERY', `${tp!.name.split(' ')[0]} checked it`, 'The payment is on hold for a review, so it was not released yet. We’ll tell you when it can be.', ag!.id);
      } else if (tp!.canRelease) {
        if (!(await moveAgreement(client, ag!, 'PROCESSING_RELEASE', { releaseEligibleAt: now }, `TRUSTED:${tp!.id}`))) fail('CHANGED', 'This agreement just changed.');
        await createActivityRecord(client, tp!.ownerId, 'PAYMENT', 'Released by your trusted person', `${tp!.name.split(' ')[0]} checked it and released the money for you.`, ag!.id);
      } else {
        if (ag!.status !== 'READY_FOR_RELEASE') await startInspection(client, ag, `TRUSTED:${tp!.id}`);
        await createActivityRecord(client, tp!.ownerId, 'DELIVERY', `${tp!.name.split(' ')[0]} checked it · release when ready`, 'Your trusted person says it arrived and looks right. Release with one tap.', ag!.id);
      }
      return JSON.stringify(await view());
    }
    case 'report': {
      if (!tp!.canReport) fail('FORBIDDEN', 'You’re not allowed to report for this delivery.');
      if (done) return JSON.stringify(await view());
      const reason = String(p.reason ?? '').trim();
      const keys: string[] = Array.isArray(p.photoKeys) ? p.photoKeys.filter((k: unknown) => typeof k === 'string' && k.startsWith(`trusted/${tp!.id}/`)) : [];
      if (!reason) fail('REASON', 'Pick what’s wrong.');
      if (!keys.length) fail('PHOTOS', 'Add photos so there’s evidence.');
      await client.models.TrustedPerson.update({ id: tp!.id, status: 'REPORTED', reportReason: reason, reportPhotoKeys: keys, actedAt: now });
      await holdRelease(client, ag, 'TRUSTED_PERSON_REPORT', `TRUSTED:${tp!.id}`);
      if (ag!.activeShipmentId) {
        const { data: s } = await client.models.Shipment.get({ id: ag!.activeShipmentId });
        if (s) await appendDeliveryEvent(client, s, { type: 'ISSUE', source: 'TRUSTED_PERSON', actorId: `TRUSTED:${tp!.id}`, note: reason, mediaKeys: keys });
      }
      await createActivityRecord(client, tp!.ownerId, 'DISPUTE', `${tp!.name.split(' ')[0]} reported a problem`, `${reason}. Your money stays locked. Open the agreement to start a dispute.`, ag!.id);
      return JSON.stringify(await view());
    }
    case 'uploadUrl': {
      // Pre-signed PUT for report photos (max 5). Key prefix is enforced in 'report'.
      const { S3Client, PutObjectCommand } = await import('@aws-sdk/client-s3');
      const { getSignedUrl } = await import('@aws-sdk/s3-request-presigner');
      const key = `trusted/${tp!.id}/${Date.now()}-${Math.round(Math.random() * 1e6)}.jpg`;
      const url = await getSignedUrl(new S3Client({}), new PutObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key, ContentType: 'image/jpeg' }), { expiresIn: 600 });
      return JSON.stringify({ key, url });
    }
  }
  logger.warn('unknown action', { action: event.arguments.action });
  return fail('UNKNOWN_ACTION');
};
