import { fail } from './auth.utils';
import { blockedEitherWay } from './blocks';

/**
 * Home's "Pay again": a buyer starts a new deal with a seller they paid before, without ever seeing the seller's
 * number. The app sends the finished deal's id (againOf); the server locks the new deal's link to that seller's
 * verified number, the same as if the buyer had typed it.
 */
export async function payAgainPhone(client: any, sub: string, againOf: unknown, draft: { initiatorRole?: string; recipientId?: string | null }): Promise<string> {
  if (typeof againOf !== 'string' || !againOf || againOf.length > 100) fail('INVALID_AGAIN', 'Choose who to pay again.');
  if (draft.initiatorRole !== 'SENDER' || draft.recipientId) fail('INVALID_AGAIN', 'Only a buyer can pay someone again.');
  const { data: old } = await client.models.Agreement.get({ id: againOf });
  // Only the buyer of a deal that finished cleanly: never someone else's deal, a cancelled one or a refund.
  if (!old || old.senderId !== sub || old.status !== 'RELEASED' || !old.recipientId) fail('NOT_FOUND', 'We couldn’t find that past deal.');
  if (await blockedEitherWay(client, sub, old.recipientId)) fail('BLOCKED', 'You can’t start a deal with this person on Cleer.');
  const { data: seller } = await client.models.User.get({ id: old.recipientId });
  if (!seller?.phoneNumber || seller.isPhoneVerified === false || ['FROZEN', 'CLOSED'].includes(seller.accountStatus ?? '')) {
    fail('AGAIN_UNAVAILABLE', 'This seller can’t be paid again from here. Ask them for a new payment link.');
  }
  return seller.phoneNumber;
}
