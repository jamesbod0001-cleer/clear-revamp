import { alreadyRatedDeal, canRateCompletedDeal, completedDealRatingDeadline, dealRatingId, findDealRating, ratingEditable, ratingTags, ratingTagsFor } from './completed-deal-followup';
import { refreshTrust } from './trust';
import { fail } from './auth.utils';


/**
 * Rating the other side of a finished deal: 1 to 5 stars and the tags the app offers. One rule for the app
 * (growth-action submitRating) and for a rating sent from WhatsApp (client-write submitRating, "RATE 5").
 * `p`: { agreementId, stars, tags?, edit? }. `now` is an ISO time.
 */
export async function submitDealRating(client: any, sub: string, p: any, now: string) {
  const stars = p.stars;
  if (!Number.isInteger(stars) || stars < 1 || stars > 5) fail('INVALID_STARS');
  const { data: ag } = await client.models.Agreement.get({ id: p.agreementId });
  if (!canRateCompletedDeal(ag, sub)) fail('NOT_ALLOWED', 'You can rate a deal after it is completed.');
  const at = Date.parse(now);
  const agId = ag!.id;
  const mine = await findDealRating(client, agId, sub);
  const tags = p.tags ?? [];
  if (!Array.isArray(tags) || tags.length > ratingTags.length ||
      tags.some((tag: string) => !ratingTagsFor(ag, sub).includes(tag)) || new Set(tags).size !== tags.length || p.comment != null) {
    fail('INVALID_RATING', 'Choose from the rating tags shown in Cleer.');
  }
  if (mine) {
    if (p.edit !== true) fail('ALREADY_RATED', 'You already rated this deal.');
    if (!ratingEditable(mine, at)) fail('RATING_EDIT_CLOSED', 'You can edit a rating for 24 hours after sending it.');
    const result: any = await client.graphql({
      query: 'mutation EditRating($input: UpdateRatingInput!, $condition: ModelRatingConditionInput) { updateRating(input: $input, condition: $condition) { id } }',
      variables: { input: { id: mine.id, stars, tags }, condition: {
        agreementId: { eq: agId }, raterId: { eq: sub }, createdAt: { eq: mine.createdAt },
      } },
    });
    if (result.errors?.length || !result.data?.updateRating) fail('RATING_FAILED', 'We could not save your rating. Try again.');
  } else {
    if (!(at < completedDealRatingDeadline(ag))) fail('RATING_CLOSED', 'The seven-day rating period has ended.');
    const rateeId = ag!.senderId === sub ? ag!.recipientId! : ag!.senderId!;
    const id = dealRatingId(agId, sub);
    const created = await client.models.Rating.create({ id, agreementId: agId, raterId: sub, rateeId, stars,
      tags, participants: ag!.participants, createdAt: now });
    if (created.errors?.length || !created.data) {
      if (await alreadyRatedDeal(client, agId, sub)) fail('ALREADY_RATED', 'You already rated this deal.');
      fail('RATING_FAILED', 'We could not save your rating. Try again.');
    }
    await refreshTrust(client, rateeId);
  }
  // Rating back reveals the rating this person received for the deal, so their own summary can change too.
  await refreshTrust(client, ag!.senderId === sub ? ag!.recipientId! : ag!.senderId!).catch(() => undefined);
  await refreshTrust(client, sub).catch(() => undefined);
  return { ok: true };
}
