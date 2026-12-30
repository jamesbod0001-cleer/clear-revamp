import { staleCourierPatch, STALE_COURIER_NOTICE } from '../shared/stale-courier-quote';
import { cleanPickup, cleanParcel } from '../shared/courier-quote';
import { storedPlace } from '../shared/delivery-commit';
import { createActivityRecord } from '../shared/activity.utils';
import { claimInvitation, counterpartyField, invitationAssignmentError } from '../shared/invitation-claim';
import { refuseWhileLocked } from '../shared/takeover-lock';
import { callerContact } from '../shared/caller-contact';
import { verifiedPhone } from '../shared/contact-verification';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/join-agreement';
import type { Schema } from '../../data/resource';
import { checkSellerLimit, recordOverLimitAcceptance } from '../shared/over-limit-hold';
import { assertOwnsNamedAccount, PENDING_PAYOUT } from '../shared/cancel';
import { holdForNewBank } from '../shared/new-bank-hold';
import { blockedEitherWay } from '../shared/blocks';
import { listAll } from '../shared/list-all';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

/**
 * v5 full replacement (v3 link security + original payout/milestone linking + account-limit check).
 * Errors are "CODE|message"; the app's LinkLockedView maps the codes.
 */
const safeJson = (s: string) => { try { return JSON.parse(s); } catch { return {}; } };
const err = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };
const parseOptions = (raw: unknown): any => (typeof raw === 'string' ? safeJson(raw) : raw ?? {});
const OPEN = ['AWAITING_RECIPIENT', 'AWAITING_FUNDING'];

export const handler: Schema['joinAgreement']['functionHandler'] = async (event) => {
  const { shortCode } = event.arguments;
  const identity = event.identity as any;
  const callerId: string | undefined = identity?.sub;
  let callerPhone: string | undefined;
  if (!callerId) err('UNAUTHORIZED', 'Please sign in again.');

  const { data: rows } = await client.models.Agreement.listAgreementByShortCode({ shortCode });
  const item = rows?.[0];
  if (!item) err('LINK_UNAVAILABLE', 'This link is not available.');

  const participants = item!.participants ?? [];
  const isCallerSender = item!.initiatorRole === 'RECIPIENT';
  const isCallerRecipient = item!.initiatorRole === 'SENDER';

  /**
   * A buyer paying to a bank account creates a placeholder destination they own; the seller claims it on joining.
   * Only that placeholder moves. A destination owned by anyone else is never reassigned: the agreement instead asks
   * the seller to choose a payout bank in their own name when accepting.
   */
  const ensurePayoutDestinationUser = async () => {
    // A bank-account deal keeps the account the buyer named; joining never replaces it with a placeholder.
    if (!isCallerRecipient || !item!.recipientAccountNumber || !item!.recipientBankCode || item!.recipientAccountNumber === PENDING_PAYOUT || (item as any).payoutLocked) return;
    try {
      const { data: d } = await client.models.PayoutDestination.get({ accountNumber: item!.recipientAccountNumber, bankCode: item!.recipientBankCode });
      if (d?.userId === callerId) return;
      if (d && d.userId === item!.initiatorId) {
        // The account becomes this person's payout bank now, so its 24-hour new-bank wait starts now. The hold is
        // saved first: if it cannot be, the account is not handed over.
        await holdForNewBank(client, callerId!);
        await client.models.PayoutDestination.update({ accountNumber: item!.recipientAccountNumber, bankCode: item!.recipientBankCode, userId: callerId });
        return;
      }
      if (OPEN.includes(item!.status ?? '') && !item!.acceptedAt) {
        await client.models.Agreement.update({ id: item!.id, recipientAccountNumber: PENDING_PAYOUT, recipientBankCode: PENDING_PAYOUT, lastUpdatedBy: callerId });
      }
    } catch (e) { console.error('PayoutDestination link failed', e); }
  };

  /**
   * Everyone on the deal goes on each of its stages, or the person joining can't see or release them. Safe to run
   * again: a join that stopped after the deal was claimed is finished by the next try, which comes through here.
   */
  const syncStages = async (onDeal: string[]) => {
    if (item!.disbursementType !== 'MILESTONES') return;
    const ms = await listAll<any>(nextToken => client.models.Milestone.list({ filter: { agreementId: { eq: item!.id } }, nextToken }));
    for (const m of ms) {
      if (onDeal.every(p => (m.participants ?? []).includes(p))) continue;
      const r = await client.models.Milestone.update({ id: m.id, participants: [...new Set([...(m.participants ?? []), ...onDeal])] });
      if (r.errors?.length) err('JOIN_RETRY_REQUIRED', 'You have joined, but the stages are not set up yet. Try again to finish.');
    }
  };

  // Accept anyway (Edge-Limit-Mid): only the seller has a limit to accept over.
  const options = parseOptions((event.arguments as any).options);
  const acceptOverLimit = isCallerRecipient && options?.acceptOverLimit === true;

  /**
   * The acceptance is logged once, under a fixed id, as the last step of a join: a join without it stopped part-way
   * and the next try finishes it. A join made before this was logged under a random id, and counts as finished.
   */
  const acceptedId = `accepted-${item!.id}-${callerId}`;
  const joinFinished = async () => {
    if ((await client.models.LinkEvent.get({ id: acceptedId })).data) return true;
    const earlier = await listAll<any>(nextToken => client.models.LinkEvent.linkEventsByAgreement({ agreementId: item!.id },
      { filter: { type: { eq: 'ACCEPTED' }, actorId: { eq: callerId } }, nextToken }));
    return earlier.length > 0;
  };

  /**
   * Everything after the deal is claimed and its stages set up. Each step is safe to repeat (the part over is recorded
   * once, notes have fixed ids, writes set the same values) and the acceptance is logged last.
   */
  const finishJoin = async (overLimit: Awaited<ReturnType<typeof checkSellerLimit>>) => {
    if (overLimit) await recordOverLimitAcceptance(client, callerId!, item as any, overLimit);
    await courierOnAccept(item!, callerId!, options);
    await ensurePayoutDestinationUser();
    const r = await client.models.LinkEvent.create({ id: acceptedId, agreementId: item!.id, type: 'ACCEPTED', actorId: callerId,
      participants: participants.filter(p => p !== callerId), createdAt: new Date().toISOString() });
    if (r.errors?.length && !(await client.models.LinkEvent.get({ id: acceptedId })).data) err('JOIN_RETRY_REQUIRED', 'You have joined, but the deal is not set up yet. Try again to finish.');
  };

  // Joining a buyer's deal names who is paid (a placeholder payout account moves to the seller), so a locked account
  // can't, as with acceptBuyerInvitation; nor can it finish such a join. A buyer joining to pay in is not stopped.
  if (isCallerRecipient && item!.initiatorId !== callerId) await refuseWhileLocked(callerId!);

  if (participants.includes(callerId!)) { // idempotent: a retry finishes a join that stopped part-way
    await syncStages(participants);
    const joiner = item!.initiatorId !== callerId && (item as any)[counterpartyField(item!)] === callerId;
    if (joiner && OPEN.includes(item!.status ?? '') && !await joinFinished()) {
      // The part over the limit was worked out when the deal was claimed; it is worked out again only if asked for.
      await finishJoin(acceptOverLimit ? await checkSellerLimit(client, callerId!, item as any, true) : null);
    } else await ensurePayoutDestinationUser();
    return item!.id;
  }
  // Report and block: no new deal with someone either side has blocked.
  if (await blockedEitherWay(client, callerId, item!.initiatorId)) err('BLOCKED', 'You can’t start a deal with this person on Cleer.');

  const log = (type: 'BLOCKED_WRONG_NUMBER' | 'EXPIRED_ATTEMPT') =>
    client.models.LinkEvent.create({ agreementId: item!.id, type, actorId: callerId, participants, createdAt: new Date().toISOString() });

  if (item!.linkRevokedAt || (item!.linkExpiresAt && new Date(item!.linkExpiresAt) < new Date())) { await log('EXPIRED_ATTEMPT'); err('LINK_EXPIRED', 'This link has expired. Ask for a new one.'); }
  if (!OPEN.includes(item!.status ?? '')) err('LINK_UNAVAILABLE', 'This agreement is no longer open.');
  if (item!.initiatorId === callerId) err('CANNOT_JOIN_OWN_AGREEMENT', 'You created this agreement.');
  if (item!.linkLocked && item!.invitedPhone) callerPhone = verifiedPhone(await callerContact(event, callerId!));
  if (item!.linkLocked && item!.invitedPhone && (!callerPhone || callerPhone !== item!.invitedPhone)) { await log('BLOCKED_WRONG_NUMBER'); err('LINK_LOCKED_TO_OTHER_NUMBER', 'This link was sent to a different phone number.'); }
  const assignmentError = invitationAssignmentError(item!, callerId!);
  if (assignmentError) err(assignmentError, 'This invitation is assigned to another Cleer account. Sign in with the assigned account or ask the sender for a corrected agreement.');
  // Pay to a bank account: only the owner of the account the buyer named may go on the deal (and so see it in full).
  if (isCallerRecipient && (item as any).payoutLocked) await assertOwnsNamedAccount(client, callerId!, item, 'This deal pays into a bank account that isn’t yours on Cleer.');

  // Account limit (daily, limits.ts), on the item price only (delivery passes through to the courier). A seller over
  // it may accept anyway (Edge-Limit-Mid): the part over is worked out here, and their payout waits for it.
  const overLimit = await checkSellerLimit(client, callerId!, item as any, acceptOverLimit);

  await claimInvitation(client, item!, callerId!);
  // The stages first: they are what a failure in a later step would otherwise leave without the new person.
  await syncStages([...new Set([...participants, callerId!])]);
  await finishJoin(overLimit);

  return item!.id;
};

/**
 * Courier details settled in the same step as accepting a deal the buyer made.
 *  - The buyer chose a courier price from someone's saved pickup address. If a different person accepts, that price
 *    is not theirs: delivery comes off and the buyer is told, so nobody pays for a route that is not the real one.
 *  - The seller confirms the parcel as the buyer described it, or offers courier with their own pickup and weight.
 * Changing the parcel re-prices the courier, which happens right after in delivery-action (confirmParcel).
 */
export async function courierOnAccept(item: any, sellerId: string, raw: unknown) {
  if (item.initiatorRole !== 'SENDER') return; // only the person being paid has a parcel to describe
  const options: any = typeof raw === 'string' ? JSON.parse(raw) : raw ?? {};
  const buyerId = item.senderId ?? item.initiatorId;
  // Part of a join a retry finishes (handler above): each note has a fixed id, so it is sent once, and is sent before
  // the change it tells of, so a change that is saved has always been told.
  const tellBuyer = async (id: string, type: 'DELIVERY', title: string, body: string) => {
    if (!buyerId || (await client.models.Activity.get({ id })).data) return;
    await createActivityRecord(client, buyerId, type, title, body, item.id, undefined, item.description, id);
  };
  const save = async (patch: Record<string, unknown>) => {
    const r = await client.models.Agreement.update({ id: item.id, ...patch } as any);
    if (r?.errors?.length) err('JOIN_RETRY_REQUIRED', 'You have joined, but the delivery details are not saved yet. Try again to finish.');
  };
  let quote: any = null;
  try { quote = typeof item.deliveryQuote === 'string' ? JSON.parse(item.deliveryQuote) : item.deliveryQuote; } catch { /* none */ }
  if (item.deliveryFeeState === 'QUOTED' && quote) {
    const stale = staleCourierPatch(item, sellerId);
    if (stale) {
      await tellBuyer(`stale-courier-${item.id}-${sellerId}`, 'DELIVERY', STALE_COURIER_NOTICE.title, STALE_COURIER_NOTICE.body);
      await save(stale);
      return;
    }
    if (options?.parcelConfirmed === true) await save({ deliveryParcelConfirmed: true });
    return;
  }
  const offer = options?.courier;
  if (!offer) return;
  const goods = String(item.category ?? '').toLowerCase() === 'physical_goods';
  if (item.disbursementType !== 'ONE_TIME' || item.currency !== 'NGN' || !goods || item.storefrontListingId || item.serviceKind) return;
  const saved = offer.useSaved === true ? storedPlace(((await client.models.User.get({ id: sellerId })).data as any)?.courierPickup) : null;
  const pickup = saved ?? cleanPickup(offer.pickup);
  if (!saved && offer.saveAsDefault !== false) await client.models.User.update({ id: sellerId, courierPickup: JSON.stringify(pickup) } as any);
  const parcel = cleanParcel(offer);
  await tellBuyer(`courier-offer-${item.id}-${sellerId}`, 'DELIVERY', 'Courier delivery available', 'The seller can send this by courier. See the price and add it before you pay.');
  await save({ deliveryPickup: JSON.stringify(pickup), deliveryParcel: JSON.stringify(parcel), deliveryParcelConfirmed: true });
}
