import { sellerMayAcceptOrders, publicSeller } from './public-seller';
import { assertPaymentsAvailable } from './payment-readiness';
import { updateVolume } from './volume-reservations';

const fail = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };

/** Whether this agreement may take a payment now. Same rules for the proxy and hosted checkout. */
export async function assertPayable(client: any, a: any, callerId?: string) {
  assertPaymentsAvailable();
  if (!a || !(a.participants ?? []).includes(callerId)) fail('NOT_FOUND', 'Agreement not found.');
  if (a.senderId !== callerId) fail('FORBIDDEN', 'Only the buyer can fund this agreement.');
  if (a.status !== 'AWAITING_FUNDING') fail('NOT_PAYABLE', 'This agreement is not waiting for payment.');
  // v7: buyer-created agreements can only be paid after the seller accepts, and within 48h of that.
  if (a.initiatorRole === 'SENDER' && !a.acceptedAt) fail('NOT_ACCEPTED', 'The seller hasn’t accepted yet. You’ll pay once they do.');
  if (a.payBy && Date.parse(a.payBy) <= Date.now()) fail('PAY_EXPIRED', 'The time to pay has passed. Start a new agreement.');
  // Money must have somewhere to go: a named seller with a chosen payout bank (not the invite placeholder).
  if (!a.recipientId || !a.recipientAccountNumber || !a.recipientBankCode || a.recipientAccountNumber === 'PENDING') fail('NOT_ACCEPTED', 'The seller hasn’t chosen where to be paid yet.');
  if (a.paymentLinkId || a.storefrontListingId) {
    const seller = await client.models.User.get({ id: a.recipientId });
    if (seller.errors?.length || !sellerMayAcceptOrders(seller.data) ||
        (a.storefrontListingId && !publicSeller(seller.data)?.verified)) {
      fail('SELLER_UNAVAILABLE', 'This seller cannot take payments right now.');
    }
  }
  if (a.storefrontQuantity != null) {
    const listing = await client.models.Listing.get({ id: a.storefrontListingId });
    if (listing.errors?.length) fail('LISTING_UNAVAILABLE', 'We could not check the item. Please try again.');
    if (!listing.data?.active || (listing.data.stock != null && listing.data.stock < a.storefrontQuantity)) {
      fail('OUT_OF_STOCK', 'This item is no longer available. No payment was taken.');
    }
  }
  await updateVolume(a, 'reserve', client.volumeStore); // LIMIT_EXCEEDED|… → app shows the verify-NIN sheet
}
