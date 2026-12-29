import { checkoutRequestId, existingCheckout } from './checkout-request';
import { lockedHostedCheckout } from './hosted-checkout-lock';
import { randomInt } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import { RULES, gatewayFeeFor } from './rules';
import { guestKey } from './guest-risk';
import { assertNotBlocked } from './blocks';
import { sellerMayAcceptOrders } from './public-seller';
import { preAccepted, sellerPayoutDestination } from './seller-checkout';
import { payCodeAmountAllowed, payCodeBand, payCodeMaxPerBuyer, payCodeOpen } from './pay-code-guard';
import { linkChannel } from './link-sales';
import { dropoffPlace, dropoffArea, sealAddress } from './courier-quote';
import { quoteCommitFields, storedPlace } from './delivery-commit';
import { assertPayable } from './payment-eligibility';
import { dropUnpaidWaiver } from './promo-use';
import { collectTotal, feeShares } from './level-perks';
import { hostedCardsEnabled } from './payment-capabilities';
import { guestTrackKey, guestTrackLink } from './guest-texts';

/**
 * Pay without an account, step 2 (PayBtn-6): a guest who passed the BVN check (guest-identity.ts) makes a deal from a
 * seller's link and pays it on Flutterwave's page. Built for a high-risk market:
 * - Only fixed-price links: no amount the guest types, no monthly retainer.
 * - Limits inside CBN Tier 1 (RULES.guestPay): per deal, per day, per month and deals a day, counted in one
 *   conditional write each, so two payments at once can't both slip under a limit. A deal is counted once, when its
 *   payment starts, however many times the guest retries the page.
 * - Every link check a signed-in buyer gets (active link, seller able to take orders, pay code open, the seller's
 *   per-buyer limit, blocks), and a seller can't pay their own link from their own number.
 * - Guest deals never get a fee-free offer or count toward rewards (bring-buyers.ts leaves "guest-" buyers out).
 * - The buyer is a server-side record "guest-<fingerprint>" with the first name from their BVN. It holds no phone
 *   number, so nothing that looks people up by number finds it; the number is kept on the deal (invitedPhone) for
 *   the texts and for "Create my account" to claim the deal later.
 */
const G = RULES.guestPay;
const fail = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const CODE = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const shortCode = () => { const c = Array.from({ length: 12 }, () => CODE[randomInt(0, CODE.length)]).join(''); return `${c.slice(0, 4)}-${c.slice(4, 8)}-${c.slice(8)}`; };

export const guestUserId = (phone: string) => `guest-${guestKey(phone)}`;
export const isGuestId = (id: unknown) => typeof id === 'string' && id.startsWith('guest-');

/** The guest's buyer record, made on first use. A guest record that staff restricted stays restricted. */
export async function ensureGuestUser(client: any, phone: string, firstName: string, now: string) {
  const id = guestUserId(phone);
  const { data: existing } = await client.models.User.get({ id });
  if (existing) {
    if (['FROZEN', 'SUSPENDED', 'CLOSED'].includes(existing.accountStatus ?? '')) fail('GUEST_REFUSED', 'For your safety, pay with a Cleer account for this one.');
    return existing;
  }
  // The record's required fields carry markers, not the number: "guest:<fingerprint>" is never a real phone number, so
  // lookups by number (recipients, invites, riders, scam checks) never land on a guest.
  const { data, errors } = await client.models.User.create({ id, identityId: 'guest', phoneNumber: `guest:${guestKey(phone)}`, flutterwaveCustomerId: 'none',
    firstName: firstName || 'Guest', lastName: '', accountStatus: 'ACTIVE', kycTier: 'PHONE',
    // No account texts go to the marker; the guest's texts go to the deal's number (step 3).
    isPhoneVerified: false, isEmailVerified: false, createdAt: now } as any);
  if (errors?.length || !data) {
    const { data: raced } = await client.models.User.get({ id });
    if (!raced) fail('TRY_AGAIN', 'We couldn’t start your order. Try again.');
    return raced;
  }
  return data;
}

type Store = { send: (cmd: any) => Promise<any> };
const lagosDay = (ms: number) => new Date(ms + 3_600_000).toISOString().slice(0, 10);

/**
 * Counts this deal's total against the guest's day and month limits and deals a day, once per deal. Throws when it
 * would go over; nothing is counted then.
 */
export async function reserveGuestSpend(phone: string, agreementId: string, amount: number, opts: { store?: Store; table?: string; now?: number } = {}) {
  const { store = db, table = process.env.AI_BUDGET_TABLE, now = Date.now() } = opts;
  if (!table) fail('UNAVAILABLE', 'Paying without an account isn’t available right now.');
  const who = guestKey(phone), day = lagosDay(now), month = day.slice(0, 7);
  const dealKey = { id: `GUESTDEAL#${agreementId}` };
  const get = async (id: string) => (await store.send(new GetCommand({ TableName: table, Key: {id}, ConsistentRead: true })))?.Item;
  const already = async () => {
    const seen = await get(dealKey.id);
    if (!seen) return false;
    if (seen.amount !== amount || (seen.who != null && seen.who !== who)) fail('PRICE_CHANGED', 'This order total changed. Contact Cleer before paying.');
    return true;
  };
  if (!Number.isFinite(amount) || amount <= 0) fail('INVALID_AMOUNT', 'Check the payment total.');
  if (await already()) return;
  if (amount > G.perDeal) fail('GUEST_LIMIT', `Without an account you can pay up to ₦${G.perDeal.toLocaleString('en-NG')} at a time. Make a free account and verify your ID to pay more.`);
  const ttl = Math.floor(now / 1000) + 40 * 86_400;
  const dayKey = `GUESTSPEND#${who}#${day}`, monthKey = `GUESTSPEND#${who}#${month}`, countKey = `GUESTCOUNT#${who}#${day}`;
  const limits = [
    { id: countKey, field: 'deals', by: 1, max: G.dealsPerDay, message: `Without an account you can make ${G.dealsPerDay} orders a day. Make a free account to order more.` },
    { id: dayKey, field: 'total', by: amount, max: G.perDay, message: `Without an account you can pay up to ₦${G.perDay.toLocaleString('en-NG')} a day. Make a free account and verify your ID to pay more.` },
    { id: monthKey, field: 'total', by: amount, max: G.perMonth, message: `Without an account you can pay up to ₦${G.perMonth.toLocaleString('en-NG')} a month. Make a free account and verify your ID to pay more.` },
  ];
  try {
    await store.send(new TransactWriteCommand({ TransactItems: [
      { Put: { TableName: table, Item: {...dealKey, who, amount, expiresAt: ttl}, ConditionExpression: 'attribute_not_exists(id)' } },
      ...limits.map(({id, field, by, max}) => ({ Update: { TableName: table, Key: {id}, UpdateExpression: `ADD ${field} :by SET expiresAt = :ttl`, ConditionExpression: `attribute_not_exists(${field}) OR ${field} <= :room`, ExpressionAttributeValues: { ':by': by, ':room': max - by, ':ttl': ttl } } })),
    ] }));
  } catch {
    if (await already()) return;
    for (const {id, field, by, max, message} of limits) {
      const row = await get(id);
      if ((row?.[field] ?? 0) + by > max) fail('GUEST_LIMIT', message);
    }
    fail('TRY_AGAIN', 'We could not confirm your payment limit. Try again.');
  }
}

/**
 * PayBtn-6: the guest's order from a seller's link. `delivery` is "COLLECT" (they collect it), or a courier price the
 * guest was shown for this link and their address (`quoteToken`). Returns the deal's id and short code.
 */
export async function createGuestDeal(client: any, phone: string, firstName: string, p: any, deps: { secret: string; now?: string }) {
  const now = deps.now ?? new Date().toISOString();
  const requestId = checkoutRequestId(guestUserId(phone), 'GUEST', String(p.linkId ?? ''), p.requestId);
  const resume = async () => {
    const a = await existingCheckout(client, requestId, guestUserId(phone), 'GUEST', String(p.linkId ?? ''));
    if (a && a.invitedPhone !== phone) fail('FORBIDDEN', 'Only the buyer can resume this order.');
    return a;
  };
  const existing = await resume();
  if (existing) return {id: existing.id, shortCode: existing.shortCode, total: collectTotal(existing), feeBearer: existing.feeBearer ?? 'SENDER'};
  const { data: l } = await client.models.PaymentLink.get({ id: String(p.linkId ?? '') });
  if (!l || !l.active) fail('UNAVAILABLE', 'This link is no longer active.');
  if (l!.amount == null || l!.monthlyRetainer === true) fail('ACCOUNT_NEEDED', 'This link needs a Cleer account to pay.');
  const amount = Number(l!.amount);
  if (p.expectedAmount != null && p.expectedAmount !== amount) fail('PRICE_CHANGED', 'The price changed. Reopen the link to review it.');
  if (amount > G.perDeal) fail('GUEST_LIMIT', `Without an account you can pay up to ₦${G.perDeal.toLocaleString('en-NG')} at a time. Make a free account and verify your ID to pay more.`);
  const { data: seller, errors: sellerErrors } = await client.models.User.get({ id: l!.ownerId });
  if (sellerErrors?.length || !sellerMayAcceptOrders(seller)) fail('UNAVAILABLE', 'This seller cannot take payments right now.');
  if (seller.phoneNumber === phone) fail('OWN_LINK', 'You can’t pay your own link.');
  if (!payCodeOpen((l as any).guardState)) fail('PAY_CODE_NOT_OPEN', 'This pay code isn’t open yet. Nobody can pay into it until Cleer has checked it.');
  if ((l as any).guardState != null) {
    const max = payCodeMaxPerBuyer(payCodeBand({ trust: seller.trustScore, completed: seller.completedCount }));
    if (!payCodeAmountAllowed(amount, max)) fail('PAY_CODE_LIMIT', 'This seller can’t take that much from one buyer on this code.');
  }
  // The first name comes from the BVN record (in the signed session), never from what the page sends.
  const guest = await ensureGuestUser(client, phone, firstName, now);
  await assertNotBlocked(client, guest.id, l!.ownerId);
  const dest = await sellerPayoutDestination(client, l!.ownerId);
  if (!dest) fail('SELLER_NO_PAYOUT', 'The seller hasn’t set up payouts yet.');
  // Where it goes: the guest's address is always taken (sealed: only the guest and, after paying, the seller see it).
  const dropoff = dropoffPlace(p.address, { abroad: false, phoneFallback: phone });
  const collect = p.delivery === 'COLLECT';
  if (!collect && p.quoteToken == null) fail('DELIVERY_NOT_CHOSEN', 'Choose delivery or collect it yourself.');
  const courier = collect ? { deliveryChoice: 'SELF' } : quoteCommitFields(deps.secret, p.quoteToken, {
    contexts: [{ k: 'paymentLink', id: l!.id }], buyer: guest.id, seller: l!.ownerId, pickup: storedPlace((l as any).pickupPlace), itemNgn: amount, weightKg: (l as any).weightKg,
  }).fields;
  if (!collect && !(l as any).deliveryEnabled) fail('COURIER_NOT_OFFERED', 'This link does not offer courier delivery.');
  const { data: ag, errors } = await client.models.Agreement.create({
    ...(requestId ? {id: requestId} : {}), shortCode: shortCode(), amount, ...courier, currency: 'NGN', disbursementType: 'ONE_TIME', category: l!.category ?? 'physical_goods', description: l!.title,
    participants: [guest.id, l!.ownerId], initiatorId: guest.id, initiatorRole: 'SENDER', senderId: guest.id, recipientId: l!.ownerId,
    recipientAccountNumber: dest!.accountNumber, recipientBankCode: dest!.bankCode,
    status: 'AWAITING_FUNDING', ...preAccepted(Date.parse(now)),
    deliveryDropoff: sealAddress(deps.secret, dropoff), deliveryDropoffArea: dropoffArea(dropoff),
    invitedPhone: phone, paymentLinkId: l!.id, paymentLinkChannel: linkChannel(p.channel), lastUpdatedBy: guest.id, createdAt: now,
  } as any);
  if (errors?.length || !ag) {
    const raced = await resume();
    if (raced) return {id: raced.id, shortCode: raced.shortCode, total: collectTotal(raced), feeBearer: raced.feeBearer ?? 'SENDER'};
    fail('CHECKOUT_UNAVAILABLE', 'We could not start this order. Please try again.');
  }
  // Who carries the Cleer fee (SENDER today; SPLIT shows "Cleer protection (split 50/50)" on the guest's page).
  return { id: ag.id, shortCode: ag.shortCode, total: collectTotal(ag), feeBearer: (ag as any).feeBearer ?? 'SENDER' };
}

/**
 * Starts Flutterwave's page for the guest's own unpaid deal: card, bank transfer, USSD or OPay. The total is counted
 * against the guest's limits first; the money is held by Cleer until the guest gives the delivery code.
 */
export async function startGuestCheckout(client: any, phone: string, p: any, deps: { store?: Store; table?: string; now?: number } = {}) {
  if (!hostedCardsEnabled()) fail('PAYMENT_METHOD_UNAVAILABLE', 'Paying without an account isn’t available right now.');
  const guestId = guestUserId(phone);
  const { data: a } = await client.models.Agreement.get({ id: String(p.agreementId ?? '') });
  await assertPayable(client, a, guestId);
  if (a!.invitedPhone !== phone) fail('FORBIDDEN', 'Only the buyer pays.');
  // Guest deals never carry a fee waiver.
  const agreement = await dropUnpaidWaiver(client, a!).catch(() => fail('TRY_AGAIN', 'We could not check this payment just now. Try again.'));
  const redirect = new URL(String(p.redirectUrl));
  const hosts = (process.env.CHECKOUT_REDIRECT_HOSTS ?? '').split(',').map(h => h.trim());
  if (redirect.protocol !== 'https:' || !hosts.includes(redirect.host)) fail('INVALID_REDIRECT', 'This payment page isn’t allowed.');
  const amount = collectTotal(agreement);
  if (p.expectedTotal != null && Math.round(Number(p.expectedTotal) * 100) !== Math.round(amount * 100)) fail('PRICE_CHANGED', 'The total changed. Check the new total before paying.');
  await reserveGuestSpend(phone, agreement.id, amount, deps);
  const { data: me } = await client.models.User.get({ id: guestId });
  const key = process.env.HANDOVER_CODE_KEY;
  const track = key ? guestTrackLink(redirect.origin, agreement.shortCode, guestTrackKey(key, agreement.id, phone)) : null;
  const result = await lockedHostedCheckout(client,guestId,{amount,currency:agreement.currency,redirectUrl:track??redirect.toString(),agreementId:agreement.id,
    customer:{email:`no-email+${guestId}@${process.env.CHECKOUT_NO_EMAIL_DOMAIN}`,name:me?.firstName||'Guest',phone}},gatewayFeeFor(agreement.amount),deps);
  return {...result,buyerFee:feeShares(agreement.amount,agreement.feeBearer,false).buyer,track};
}

/**
 * "Create my account" (PayBtn-7): when someone makes a Cleer account with a number they confirmed, the deals they made
 * as a guest with that same number move to the account. Only a confirmed number claims, only that number's guest
 * deals move, and a guest record staff froze (for example after "This wasn't me") moves nothing: staff decide.
 * The guest record is then closed, so the number pays through the account from now on. Returns how many moved.
 */
export async function claimGuestDeals(client: any, accountId: string, phone: string | null | undefined, phoneConfirmed: boolean): Promise<number> {
  if (!phoneConfirmed || !phone || isGuestId(accountId)) return 0;
  const guestId = guestUserId(phone);
  const { data: guest } = await client.models.User.get({ id: guestId });
  if (!guest || guest.accountStatus !== 'ACTIVE') return 0;
  const deals: any[] = [];
  let nextToken: string | null | undefined;
  do {
    const page = await client.models.Agreement.list({ filter: { senderId: { eq: guestId } }, limit: 200, nextToken });
    deals.push(...(page.data ?? []));
    nextToken = page.nextToken;
  } while (nextToken);
  let moved = 0;
  for (const a of deals) {
    if (a.senderId !== guestId || a.invitedPhone !== phone) continue;
    const participants = [...new Set((a.participants ?? []).map((p: string) => (p === guestId ? accountId : p)))];
    const { errors } = await client.models.Agreement.update({ id: a.id, senderId: accountId, initiatorId: a.initiatorId === guestId ? accountId : a.initiatorId, participants, lastUpdatedBy: accountId } as any);
    if (errors?.length) continue;
    const txs = await client.models.Transaction.transactionsByAgreement({ agreementId: a.id }, { limit: 50 });
    for (const t of txs.data ?? []) if (t.owner === guestId) await client.models.Transaction.update({ id: t.id, owner: accountId } as any).catch(() => undefined);
    moved++;
  }
  await client.models.User.update({ id: guestId, accountStatus: 'CLOSED' });
  return moved;
}
