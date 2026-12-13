import { payCodeBand, payCodeMaxPerBuyer } from './pay-code-guard';
import { sellerMayAcceptOrders, publicSeller } from './public-seller';
import { assertPaymentsAvailable } from './payment-readiness';
import { updateVolume } from './volume-reservations';
import { LimitExceededError } from './limits';

const fail = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };

export function deliveryPaymentBlock(a: any) {
  // Delivery to the buyer's address must be settled first, so the total they review is the total they pay.
  const sellerPicks = !a.paymentLinkId && !a.storefrontListingId && a.disbursementType === 'ONE_TIME' && String(a.category ?? '').toLowerCase() === 'physical_goods';
  if (sellerPicks && !a.deliveryDropoff && (a.deliveryPickup || a.goodsDestination === 'shippedAbroad') && !a.deliveryFeeState && a.deliveryChoice !== 'SELF') {
    return 'DELIVERY_ADDRESS_NEEDED';
  }
  if (sellerPicks && a.deliveryDropoff && !a.deliveryChoice && !a.deliveryFeeState) {
    return 'DELIVERY_NOT_CHOSEN';
  }
  return null;
}

/** Whether this agreement may take a payment now. Same rules for the proxy and hosted checkout. */
export async function assertPayable(client: any, a: any, callerId?: string) {
  assertPaymentsAvailable();
  if (!a || !(a.participants ?? []).includes(callerId)) fail('NOT_FOUND', 'Agreement not found.');
  if (a.senderId !== callerId) fail('FORBIDDEN', 'Only the buyer can fund this agreement.');
  if (a.status !== 'AWAITING_FUNDING') fail('NOT_PAYABLE', 'This agreement is not waiting for payment.');
  // A rider fee that comes out of delivery money the buyer already paid is never paid into by anyone.
  if (a.riderFeeSource === 'HELD_DELIVERY') fail('NOT_PAYABLE', 'This rider is paid from the delivery money the buyer already paid. There is nothing to pay.');
  // v7: buyer-created agreements can only be paid after the seller accepts, and within 48h of that.
  if (a.initiatorRole === 'SENDER' && !a.acceptedAt) fail('NOT_ACCEPTED', 'The seller hasn’t accepted yet. You’ll pay once they do.');
  if (a.payBy && Date.parse(a.payBy) <= Date.now()) fail('PAY_EXPIRED', 'The time to pay has passed. Start a new agreement.');
  // Money must have somewhere to go: a named seller with a chosen payout bank (not the invite placeholder).
  // A rider's fee is the exception: the rider accepts with one tap and adds a bank after delivery, before any payout
  // (rider-payments acceptRiderFeeOnly). The fee is held until then, so it can be paid in without a bank on file.
  const riderFee = a.serviceKind === 'RIDER_DELIVERY' && !!a.deliveryShipmentId && !!a.acceptedAt;
  if (!a.recipientId || (!riderFee && (!a.recipientAccountNumber || !a.recipientBankCode || a.recipientAccountNumber === 'PENDING'))) fail('NOT_ACCEPTED', 'The seller hasn’t chosen where to be paid yet.');
  const delivery = deliveryPaymentBlock(a);
  if (delivery === 'DELIVERY_ADDRESS_NEEDED') fail(delivery, 'Add where it should be delivered first. The seller then chooses delivery and you’ll see the total.');
  if (delivery === 'DELIVERY_NOT_CHOSEN') fail(delivery, 'The seller hasn’t chosen delivery yet. You’ll see the full price before you pay.');
  let payCodeLimit: number | null = null;
  if (a.paymentLinkId || a.storefrontListingId) {
    const seller = await client.models.User.get({ id: a.recipientId });
    if (seller.errors?.length || !sellerMayAcceptOrders(seller.data) ||
        (a.storefrontListingId && !publicSeller(seller.data)?.verified)) {
      fail('SELLER_UNAVAILABLE', 'This seller cannot take payments right now.');
    }
    if (a.paymentLinkId) {
      const link = await client.models.PaymentLink.get({ id: a.paymentLinkId });
      if (link.errors?.length) fail('TRY_AGAIN', 'Could not verify this payment link. Try again.');
      if (link.data?.guardState != null) {
        payCodeLimit = payCodeMaxPerBuyer(payCodeBand({ trust: seller.data?.trustScore, completed: seller.data?.completedCount }));
      }
    }
  }
  if (a.storefrontQuantity != null) {
    const listing = await client.models.Listing.get({ id: a.storefrontListingId });
    if (listing.errors?.length) fail('LISTING_UNAVAILABLE', 'We could not check the item. Please try again.');
    if (!listing.data?.active || (listing.data.stock != null && listing.data.stock < a.storefrontQuantity)) {
      fail('OUT_OF_STOCK', 'This item is no longer available. No payment was taken.');
    }
  }
  try {
    await updateVolume(a, 'reserve', client.volumeStore, payCodeLimit);
  } catch (error) {
    // The other side's account is frozen or closed: saying "your account is restricted" to the payer is wrong.
    if ((error as any)?.message === 'ACCOUNT_RESTRICTED' && (error as any).userId && (error as any).userId !== callerId) {
      fail('SELLER_UNAVAILABLE', 'This seller can’t take payments right now. No payment was taken.');
    }
    // The buyer cannot fix the seller's limit and must not see the seller's figures; the seller is told instead.
    if (!(error instanceof LimitExceededError) || error.userId === callerId) throw error;
    await tellSellerLimitBlocked(client, a, error);
    fail('SELLER_LIMIT_REACHED', error.idRequired
      ? 'The seller has not verified their ID on Cleer yet. Ask them to verify, then try again. No payment was taken.'
      : 'The seller cannot take this payment yet. Ask them to raise their Cleer account limit, then try again. No payment was taken.');
  }
}

async function tellSellerLimitBlocked(client: any, a: any, error: LimitExceededError) {
  try {
    const id = `seller-limit-${a.id}`;
    if ((await client.models.Activity.get({ id })).data) return;
    await client.models.Activity.create({
      id, userId: error.userId, type: 'AGREEMENT', entityId: a.id, isRead: false, createdAt: new Date().toISOString(),
      heading: 'A buyer could not pay you',
      supportingText: error.idRequired
        ? 'Verify your NIN or BVN to accept payments. It takes about 2 minutes.'
        : error.tier === 'BUSINESS'
        ? 'This payment would take your account past its limit. Contact Cleer Support to continue.'
        : `This payment would take your account past its limit. Verify your ${error.tier === 'PHONE' ? 'NIN' : 'business'} to accept it.`,
    });
  } catch { /* the refusal still stands; telling the seller is best effort */ }
}
