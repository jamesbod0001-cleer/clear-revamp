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
import { RULES } from '../shared/rules';
import { setHandoverCode } from '../shared/handover-code';
import { holdRelease } from '../shared/dispute-holds';
import { withinRateLimit } from '../shared/rate-limit';
import { listAll } from '../shared/list-all';
import { kindOf, usesHandoverCode, canMove, courierName, moveShipment, cleerWitnessedMove } from '../shared/delivery-rules';

const logger = new Logger({ serviceName: 'trusted-link' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const fail = (code: string, msg = code): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };
const sha = (s: string) => createHash('sha256').update(s).digest('hex');
const CHECKS = ['match', 'works', 'damage'];
// A link is a bearer secret sent by text. It may release money on its own only when a rider, courier or bus park
// booked through Cleer has already moved the item; otherwise the owner confirms the release.
// Cleer's own record that the item moved: a rider or courier that reports to Cleer itself. A bus (the seller says it
// left) and the seller's own waybill are the seller's word only, so they never let the link release money alone.
const cleerCarried = (s: any) => !!s && ['RIDER', 'COURIER_BOOKED', 'COURIER_PRACTICE'].includes(kindOf(s));
// The link holder shows a code only where a person takes one at the handover.
const needsCode = (s: any) => !s || usesHandoverCode(kindOf(s));
// Only goods have an item to receive and a handover code. On any other agreement the link holder checks the work and
// tells the owner; the link itself never starts a release countdown or moves money.
const isGoods = (a: any) => a.category === 'physical_goods' || a.category === 'PHYSICAL_GOODS' || !!a.activeShipmentId;
const STAGE = 'stage:';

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
  const goods = isGoods(ag);
  const first = tp!.name.split(' ')[0];
  const currentStage = async () => {
    if (ag!.disbursementType !== 'MILESTONES') return null;
    const all = await listAll<any>(nextToken => client.models.Milestone.list({ filter: { agreementId: { eq: ag!.id } }, nextToken } as any) as any);
    return all.sort((x, y) => x.order - y.order).find(m => !['RELEASED', 'PROCESSING_RELEASE'].includes(m.status)) ?? null;
  };

  const shipmentNow = async () => ag!.activeShipmentId ? (await client.models.Shipment.get({ id: ag!.activeShipmentId })).data : null;
  const view = async () => {
    const delivery = goods ? await shipmentNow() : null;
    const [{ data: owner }, { data: seller }] = await Promise.all([client.models.User.get({ id: tp!.ownerId }), ag!.recipientId ? client.models.User.get({ id: ag!.recipientId }) : Promise.resolve({ data: null })]);
    const handoverCode = tp!.codeRevealedAt ? (tp as any).handoverCode ?? null : null;
    if (!goods) {
      const stage = await currentStage();
      return {
        kind: 'SERVICE', firstName: first, ownerFirstName: owner?.firstName ?? '', item: ag!.description, sellerFirstName: (seller as any)?.firstName ?? '',
        amount: ag!.amount, status: tp!.status, canReport: tp!.canReport, canRelease: false, checks: [], handoverCode: null, expiresAt: tp!.linkExpiresAt, release: 'NONE',
        stage: stage ? { name: stage.name, amount: stage.amount, confirmed: (tp!.checks ?? []).includes(STAGE + stage.id) } : null,
      };
    }
    const abroad = (tp as any).role === 'ABROAD_RECIPIENT';
    return {
      kind: 'GOODS',
      // The receiver of a parcel sent abroad: tracking and duties, never the price or who sold it.
      ...(abroad ? { abroad: true, trackingUrl: delivery?.trackingUrl ?? null, waybillNumber: delivery?.waybillNumber ?? null, country: delivery?.destinationCountry ?? null } : {}),
      // How this parcel is delivered, so the page asks for a code only where a rider or the seller takes one.
      delivery: delivery ? kindOf(delivery) : null, needsCode: needsCode(delivery), courierName: courierName(delivery),
      firstName: tp!.name.split(' ')[0], ownerFirstName: owner?.firstName ?? '', item: ag!.description, sellerFirstName: abroad ? '' : (seller as any)?.firstName ?? '',
      amount: abroad ? null : ag!.amount, status: tp!.status, canReport: tp!.canReport, canRelease: tp!.canRelease, checks: tp!.checks ?? [], handoverCode, expiresAt: tp!.linkExpiresAt,
      // What really happened to the money, so the page never says "released" for a payment that is on hold.
      release: ag!.status === 'RELEASED' ? 'PAID' : ag!.status === 'PROCESSING_RELEASE' ? 'STARTED' : 'NONE',
    };
  };

  switch (event.arguments.action) {
    case 'view':
      if (tp!.status === 'INVITED') await client.models.TrustedPerson.update({ id: tp!.id, status: 'OPENED' });
      return JSON.stringify(await view());
    case 'check': {
      if (done) fail('DONE', 'You’ve already finished this delivery.');
      if (!goods) fail('NOT_NEEDED', 'There is nothing to tick for this job. Confirm the stage or report a problem.');
      const key = String(p.key);
      if (!CHECKS.includes(key)) fail('BAD_CHECK');
      const set = new Set(tp!.checks ?? []);
      p.on ? set.add(key) : set.delete(key);
      await client.models.TrustedPerson.update({ id: tp!.id, checks: [...set] });
      tp!.checks = [...set];
      return JSON.stringify(await view());
    }
    case 'revealCode': {
      if (!goods) fail('NOT_NEEDED', 'There is no delivery code for this job.');
      if (!needsCode(await shipmentNow())) fail('NOT_NEEDED', 'This delivery has no delivery code. Check the item when it arrives, then approve or report a problem.');
      if ((tp!.checks ?? []).length < CHECKS.length) fail('CHECK_FIRST', 'Tick all 3 checks before you show the code.');
      if (!tp!.codeRevealedAt && ag!.activeShipmentId) {
        const { data: s } = await client.models.Shipment.get({ id: ag!.activeShipmentId });
        if (cleerCarried(s) && ['CREATED', 'BOOKED'].includes(s!.status!)) fail('NOT_YET', 'The rider hasn’t picked the item up yet. Come back when it arrives.');
      }
      if (!tp!.codeRevealedAt) {
        // Issue a fresh handover code for the trusted person (replaces the buyer's code on the shipment).
        const code = String(randomInt(0, 1_000_000)).padStart(6, '0');
        // Stored where checkHandoverCode reads it (keyed, attempt-counted); a legacy hash on the shipment is ignored once this row exists.
        if (ag!.activeShipmentId) {
          const key = process.env.HANDOVER_CODE_KEY;
          if (!key) fail('UNAVAILABLE', 'Delivery codes are unavailable. Try again shortly.');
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
      if (!goods) {
        if (!['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(ag!.status!)) fail('NOT_ACTIVE', 'This job can no longer be confirmed.');
        const stage = await currentStage();
        if (stage) {
          const key = STAGE + stage.id;
          if (!(tp!.checks ?? []).includes(key)) {
            tp!.checks = [...(tp!.checks ?? []), key];
            await client.models.TrustedPerson.update({ id: tp!.id, checks: tp!.checks, actedAt: now });
            await createActivityRecord(client, tp!.ownerId, 'DELIVERY', `${first} checked “${stage.name}” on site`, `${first} says this stage looks right. This check did not release any money. Open the agreement to approve the stage.`, ag!.id);
          }
        } else {
          await client.models.TrustedPerson.update({ id: tp!.id, status: 'APPROVED', actedAt: now, canRelease: false });
          tp!.status = 'APPROVED';
          await createActivityRecord(client, tp!.ownerId, 'DELIVERY', `${first} checked the work on site`, `${first} says it looks right. This check did not release any money. Open the agreement to approve it.`, ag!.id);
        }
        return JSON.stringify(await view());
      }
      if (!['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(ag!.status!)) fail('NOT_ACTIVE', 'This delivery can no longer be approved.');
      const s = await shipmentNow();
      // Where a code is taken at the handover, it is shown first; elsewhere the three checks are enough.
      if (needsCode(s) && !tp!.codeRevealedAt) fail('CODE_FIRST', 'Check the item and show the code to the rider first.');
      if ((tp!.checks ?? []).filter(k => CHECKS.includes(String(k))).length < CHECKS.length) fail('CHECK_FIRST', 'Tick all 3 checks before you approve.');
      // Without Cleer's own record that the item moved, the link holder's word is passed to the owner instead of releasing.
      const witnessed = cleerWitnessedMove(s);
      if (tp!.canRelease && !witnessed) tp!.canRelease = false;
      await client.models.TrustedPerson.update({ id: tp!.id, status: 'APPROVED', actedAt: now, canRelease: tp!.canRelease });
      tp!.status = 'APPROVED';
      // The handover is recorded as done only when Cleer's own record shows the move. A link holder's tick alone must
      // never write CONFIRMED or BUYER_CONFIRMED, because auto-release treats BUYER_CONFIRMED as the buyer's word.
      if (s && witnessed) {
        if (canMove(kindOf(s), s.status!, 'CONFIRMED')) {
          // The handover happened: record it so delivery (and any rider fee) is complete.
          await moveShipment(client, s, 'CONFIRMED', { confirmedAt: now, ...(s.deliveredAt ? {} : { deliveredAt: now }) });
          await appendDeliveryEvent(client, s, { type: 'BUYER_CONFIRMED', source: 'TRUSTED_PERSON', actorId: `TRUSTED:${tp!.id}`, note: `Checked by ${tp!.name}` });
        }
      }
      // A trusted person can release, but never past a risk, admin or delivery-issue hold.
      if (tp!.canRelease && (ag!.autoReleaseBlocked || ag!.payoutHold)) {
        if (ag!.status !== 'READY_FOR_RELEASE') await startInspection(client, ag, `TRUSTED:${tp!.id}`);
        await createActivityRecord(client, tp!.ownerId, 'DELIVERY', `${tp!.name.split(' ')[0]} checked it`, 'The payment is on hold for a review, so it was not released yet. We’ll tell you when it can be.', ag!.id);
      } else if (tp!.canRelease) {
        if (!(await moveAgreement(client, ag!, 'PROCESSING_RELEASE', { releaseEligibleAt: new Date(Date.parse(now) + RULES.release.coolOffMs).toISOString() }, `TRUSTED:${tp!.id}`))) fail('CHANGED', 'This agreement just changed.');
        ag!.status = 'PROCESSING_RELEASE';
        await createActivityRecord(client, tp!.ownerId, 'PAYMENT', 'Payment approved by your trusted person', `${tp!.name.split(' ')[0]} checked the delivery. You can still report a problem before the payment goes out.`, ag!.id);
      } else {
        if (ag!.status !== 'READY_FOR_RELEASE') await startInspection(client, ag, `TRUSTED:${tp!.id}`);
        await createActivityRecord(client, tp!.ownerId, 'DELIVERY', `${tp!.name.split(' ')[0]} checked it · release when ready`, 'Your trusted person says it arrived and looks right. Release with one tap.', ag!.id);
      }
      return JSON.stringify(await view());
    }
    case 'report': {
      if (!tp!.canReport) fail('FORBIDDEN', 'You’re not allowed to report for this delivery.');
      if (done) return JSON.stringify(await view());
      const reason = String(p.reason ?? '').trim().slice(0, 500);
      const keys: string[] = Array.isArray(p.photoKeys) ? p.photoKeys.filter((k: unknown) => typeof k === 'string' && k.length <= 200 && k.startsWith(`trusted/${tp!.id}/`)).slice(0, 5) : [];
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
      // A link holder gets a few upload slots a day, not an open door into the bucket.
      if (!(await withinRateLimit('trustedUpload', tp!.id, 15, 86400))) fail('TOO_MANY', 'Too many photos. Try again tomorrow.');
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
