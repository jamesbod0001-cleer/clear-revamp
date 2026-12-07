import { createHash } from 'node:crypto';
import { listAll } from './list-all';

const digest = (...parts: string[]) => createHash('sha256').update(JSON.stringify(parts)).digest('hex');
export const completionFollowupId = (agreementId: string, buyerId: string) => 'deal-followup-' + digest(agreementId, buyerId);
export const dealRatingId = (agreementId: string, raterId: string) => 'rating-' + digest(agreementId, raterId);

export function canRateCompletedDeal(agreement: any, userId: string) {
  return agreement?.status === 'RELEASED' && !agreement.serviceKind &&
    !agreement.cancelledAt && !/^(SPLIT:|DISPUTE:)/.test(agreement.statusReason ?? '') &&
    !!agreement.senderId && !!agreement.recipientId && agreement.senderId !== agreement.recipientId &&
    (agreement.senderId === userId || agreement.recipientId === userId) &&
    agreement.participants?.includes(userId);
}

export const ratingTags = ['ON_TIME', 'AS_DESCRIBED', 'GOOD_COMMUNICATION', 'PAID_PROMPTLY'];
/** Tags this person may give: only the seller rates how the buyer paid. */
export const ratingTagsFor = (agreement: any, raterId: string) =>
  ratingTags.filter(tag => tag !== 'PAID_PROMPTLY' || agreement?.recipientId === raterId);
const day = 86_400_000;
export const completedDealRatingDeadline = (agreement: any) =>
  Date.parse(agreement.releasedAt ?? agreement.completionCountedAt ?? '') + 7 * day;

export const ratingEditable = (row: any, now: number) => !!row && now < Date.parse(row.createdAt) + day;

export async function findDealRating(client: any, agreementId: string, userId: string) {
  const { data, errors } = await client.models.Rating.get({ id: dealRatingId(agreementId, userId) });
  if (errors?.length) throw new Error('Rating lookup failed');
  if (data) return data;
  // Existing ratings may have generated IDs.
  const existing = await listAll<any>(nextToken => client.models.Rating.ratingsByAgreement({ agreementId }, {
    filter: { raterId: { eq: userId } }, nextToken,
  }));
  return existing.find(r => r.raterId === userId) ?? null;
}

export const alreadyRatedDeal = async (client: any, agreementId: string, userId: string) =>
  !!await findDealRating(client, agreementId, userId);

export async function completedDealRatingView(client: any, agreement: any, userId: string, now: number) {
  if (!canRateCompletedDeal(agreement, userId)) return { available: false };
  const deadline = completedDealRatingDeadline(agreement);
  const otherId = agreement.senderId === userId ? agreement.recipientId : agreement.senderId;
  const mine = await findDealRating(client, agreement.id, userId);
  const isOpen = now < deadline;
  const other = mine || !isOpen ? await findDealRating(client, agreement.id, otherId) : null;
  return {
    available: isOpen && !mine,
    editable: ratingEditable(mine, now),
    ownStars: mine?.stars ?? null, ownTags: (mine?.tags ?? []).filter((tag: string) => ratingTags.includes(tag)),
    receivedStars: other?.stars ?? null, receivedTags: (other?.tags ?? []).filter((tag: string) => ratingTags.includes(tag)),
  };
}

export async function sendCompletionFollowup(client: any, agreement: any) {
  const buyer = agreement.senderId;
  if (!buyer || !canRateCompletedDeal(agreement, buyer)) return false;
  const seller = await client.models.User.get({ id: agreement.recipientId });
  if (seller.errors?.length) throw new Error('Follow-up setting could not be checked');
  if (seller.data?.completionFollowups !== true || ['FROZEN', 'CLOSED'].includes(seller.data.accountStatus)) return false;
  const id = completionFollowupId(agreement.id, buyer);
  const rated = await alreadyRatedDeal(client, agreement.id, buyer);
  const result = await client.models.Activity.create({
    id, userId: buyer, entityId: agreement.id, type: 'AGREEMENT', heading: 'Your Cleer receipt is ready',
    supportingText: rated ? 'Open Cleer to view or download your receipt.'
      : 'Open Cleer to view your receipt or leave a rating for the seller.',
    isRead: false, createdAt: new Date().toISOString(),
  });
  if (result.errors?.length || !result.data?.id) {
    const saved = await client.models.Activity.get({ id });
    if (saved.errors?.length || !saved.data?.id) throw new Error('Receipt notification could not be saved');
  }
  return true;
}

export const ratingReminderId = (agreementId: string, userId: string) => 'rate-reminder-' + digest(agreementId, userId);

/**
 * Like a ride app: once a deal is completed, both people are asked to rate each other (once each, retry-safe).
 * The app also opens the rating card the first time either of them opens the completed deal.
 */
export async function sendRatingReminders(client: any, agreement: any) {
  for (const [me, otherId] of [[agreement.senderId, agreement.recipientId], [agreement.recipientId, agreement.senderId]] as [string, string][]) {
    if (!me || !otherId || !canRateCompletedDeal(agreement, me)) continue;
    const { data: other } = await client.models.User.get({ id: otherId });
    const name = String(other?.firstName ?? '').trim() || 'the other person';
    const id = ratingReminderId(agreement.id, me);
    const { data: seen } = await client.models.Activity.get({ id });
    if (seen) continue;
    await client.models.Activity.create({
      id, userId: me, entityId: agreement.id, type: 'AGREEMENT', heading: `How was trading with ${name}?`,
      supportingText: 'Rate them in Cleer. It takes a few seconds, and they only see it once they rate you too.',
      isRead: false, createdAt: new Date().toISOString(),
    });
  }
}
