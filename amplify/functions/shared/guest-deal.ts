import { HOSTED_COLLECTION_ID_PREFIX } from './checkout-attempt-policy';
import { randomInt, randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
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
import { createHostedLink, HOSTED_PREFIX } from './flutterwave-v3';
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
  const seen = (await store.send(new GetCommand({ TableName: table, Key: dealKey, ConsistentRead: true })))?.Item;
  if (seen) return;
  if (amount > G.perDeal) fail('GUEST_LIMIT', `Without an account you can pay up to ₦${G.perDeal.toLocaleString('en-NG')} at a time. Make a free account and verify your ID to pay more.`);
  const ttl = Math.floor(now / 1000) + 40 * 86_400;
  const add = async (id: string, field: 'total' | 'deals', by: number, max: number) => {
    try {
      await store.send(new UpdateCommand({ TableName: table, Key: { id }, UpdateExpression: `ADD ${field} :by SET expiresAt = :ttl`,
        ConditionExpression: `attribute_not_exists(${field}) OR ${field} <= :room`, ExpressionAttributeValues: { ':by': by, ':room': max - by, ':ttl': ttl } }));
      return true;
    } catch { return false; }
  };
  const undo = (id: string, field: string, by: number) => store.send(new UpdateCommand({ TableName: table, Key: { id }, UpdateExpression: `ADD ${field} :back`, ExpressionAttributeValues: { ':back': -by } })).catch(() => undefined);
  const dayKey = `GUESTSPEND#${who}#${day}`, monthKey = `GUESTSPEND#${who}#${month}`, countKey = `GUESTCOUNT#${who}#${day}`;
  if (!(await add(countKey, 'deals', 1, G.dealsPerDay))) fail('GUEST_LIMIT', `Without an account you can make ${G.dealsPerDay} orders a day. Make a free account to order more.`);
  if (!(await add(dayKey, 'total', amount, G.perDay))) { await undo(countKey, 'deals', 1); fail('GUEST_LIMIT', `Without an account you can pay up to ₦${G.perDay.toLocaleString('en-NG')} a day. Make a free account and verify your ID to pay more.`); }
  if (!(await add(monthKey, 'total', amount, G.perMonth))) { await undo(countKey, 'deals', 1); await undo(dayKey, 'total', amount); fail('GUEST_LIMIT', `Without an account you can pay up to ₦${G.perMonth.toLocaleString('en-NG')} a month. Make a free account and verify your ID to pay more.`); }
  await store.send(new PutCommand({ TableName: table, Item: { ...dealKey, amount, expiresAt: ttl } }));
}

/**
 * PayBtn-6: the guest's order from a seller's link. `delivery` is "COLLECT" (they collect it), or a courier price the
 * guest was shown for this link and their address (`quoteToken`). Returns the deal's id and short code.
 */
export async function createGuestDeal(client: any, phone: string, firstName: string, p: any, deps: { secret: string; now?: string }) {
  const now = deps.now ?? new Date().toISOString();
  const { data: l } = await client.models.PaymentLink.get({ id: String(p.linkId ?? '') });
  if (!l || !l.active) fail('UNAVAILABLE', 'This link is no longer active.');
  if (l!.amount == null || l!.monthlyRetainer === true) fail('ACCOUNT_NEEDED', 'This link needs a Cleer account to pay.');
  const amount = Number(l!.amount);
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
    shortCode: shortCode(), amount, ...courier, currency: 'NGN', disbursementType: 'ONE_TIME', category: l!.category ?? 'physical_goods', description: l!.title,
    participants: [guest.id, l!.ownerId], initiatorId: guest.id, initiatorRole: 'SENDER', senderId: guest.id, recipientId: l!.ownerId,
    recipientAccountNumber: dest!.accountNumber, recipientBankCode: dest!.bankCode,
    status: 'AWAITING_FUNDING', ...preAccepted(Date.parse(now)),
    deliveryDropoff: sealAddress(deps.secret, dropoff), deliveryDropoffArea: dropoffArea(dropoff),
    invitedPhone: phone, paymentLinkId: l!.id, paymentLinkChannel: linkChannel(p.channel), lastUpdatedBy: guest.id, createdAt: now,
  } as any);
  if (errors?.length || !ag) fail('CHECKOUT_UNAVAILABLE', 'We could not start this order. Please try again.');
  return { id: ag.id, shortCode: ag.shortCode, total: collectTotal(ag) };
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
  const reference = `${agreement.id.replace(/[^a-zA-Z0-9]/g, '').slice(0, 8)}${randomUUID().replace(/-/g, '').slice(0, 16)}`;
  const flutterwaveId = `${HOSTED_PREFIX}${reference}`;
  const { data: started, errors } = await client.models.Transaction.create({ id: `${HOSTED_COLLECTION_ID_PREFIX}${reference}`, agreementId: agreement.id, reference, flutterwaveId, amount, currency: agreement.currency,
    cleerFee: 0, gatewayFee: gatewayFeeFor(agreement.amount), paymentMethodType: 'CARD', status: 'PENDING', owner: guestId, lastUpdatedBy: guestId } as any);
  if (errors?.length) fail('CREATE_FAILED', 'We couldn’t start the payment. Try again.');
  const { data: me } = await client.models.User.get({ id: guestId });
  try {
    // The return page verifies order status independently of any payment redirect parameters.
    const key = process.env.HANDOVER_CODE_KEY;
    const track = key ? guestTrackLink(redirect.origin, agreement.shortCode, guestTrackKey(key, agreement.id, phone)) : null;
    const link = await createHostedLink({ reference, amount, currency: agreement.currency, redirectUrl: track ?? redirect.toString(), agreementId: agreement.id,
      customer: { email: `no-email+${guestId}@${process.env.CHECKOUT_NO_EMAIL_DOMAIN}`, name: me?.firstName || 'Guest', phone } });
    return { link, reference, amount, buyerFee: feeShares(agreement.amount, agreement.feeBearer, false).buyer, track };
  } catch {
    if (started?.id) await client.models.Transaction.update({ id: started.id, status: 'FAILED', lastUpdatedBy: guestId } as any).catch(() => undefined);
    return fail('CARD_CHECKOUT_UNAVAILABLE', 'The payment page isn’t available right now. Try again later.');
  }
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
    const txs = await client.models.Transaction.list({ filter: { agreementId: { eq: a.id } }, limit: 50 });
    for (const t of txs.data ?? []) if (t.owner === guestId) await client.models.Transaction.update({ id: t.id, owner: accountId } as any).catch(() => undefined);
    moved++;
  }
  await client.models.User.update({ id: guestId, accountStatus: 'CLOSED' });
  return moved;
}
