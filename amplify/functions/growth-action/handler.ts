import { activeNotices } from '../shared/service-notice';
import { assertNotBlocked } from '../shared/blocks';
import { RULES, payoutSendCost } from '../shared/rules';
import { plainMoney } from '../shared/currency.utils';
import { shownRating } from '../shared/rating-summary';
import { withinRateLimit } from '../shared/rate-limit';
import { avaTurn, parseSpokenSearch, spokenAnswer, VOICE_EXPECT } from '../shared/voice-search';
import { ensureReferralCode, usersWithReferralCode } from '../shared/referral-code';
import { scamCheck, addScamReport } from '../shared/scam-shield';
import { hearSpeech, previewSpeech } from '../shared/speech';
import { AVA_VOICE, avaVoice, sayable } from '../shared/ava-voice';
import { shopProducts } from '../shared/shop-product-lookup';
import { nearbySearch } from '../shared/nearby-search';
import { askShopForBuyer, productRequestAction } from '../shared/product-requests';
import { ShopAskStore } from '../shared/shop-ask';
import { InvokeCommand, LambdaClient } from '@aws-sdk/client-lambda';
import { buyAgain, reorderInfo } from '../shared/reorder';
import { payAgain } from '../shared/pay-again';
import { reminderSuggestionsFor } from '../shared/reminder-suggestions';
import { sellerMayAcceptOrders } from '../shared/public-seller';
import { alreadyRatedDeal, canRateCompletedDeal, completedDealRatingDeadline, completedDealRatingView, dealRatingId, findDealRating, ratingEditable, ratingTags, ratingTagsFor } from '../shared/completed-deal-followup';
import { maskedPayeeName } from '../shared/collaborator-payouts';
import { sendPendingAgreementReminder } from '../shared/agreement-reminder';
import { retainerReminderAction, retainerAgreementId } from '../shared/retainer-reminders';
import { retainerPeriod } from '../shared/retainer-period';
import { checkoutRequestId, existingCheckout } from '../shared/checkout-request';
import { preAccepted, sellerPayoutDestination } from '../shared/seller-checkout';
import { assertOwnUploads } from '../shared/upload-ownership';
import { discoverableByPhone } from '../shared/contact-verification';
import { agreementOptionsPatch } from '../shared/agreement-create';
import { cleanPickup, cleanParcel } from '../shared/courier-quote';
import { quoteCommitFields, storedPlace } from '../shared/delivery-commit';
import { assertPaymentsAvailable } from '../shared/payment-readiness';
import { createHash, randomInt, randomUUID } from 'node:crypto';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/growth-action';
import type { Schema } from '../../data/resource';
import { caller, fail, isParticipant } from '../shared/auth.utils';
import { bindReferral, claimWithdrawal, settleWithdrawal } from '../shared/referral-money';
import { newBankHoldAfterResetCheck, isFirstBank, releaseStore } from '../shared/new-bank-hold';
import { passwordResetAtMs } from '../shared/password-reset-guard';
import { mayBindReferral, withdrawBlock } from '../shared/reward-eligibility';
import { listAll } from '../shared/list-all';
import { getAccessToken, getBaseUrl, resolveAccountName } from '../shared/flutterwave.client';

import { bankRecipientLookup } from '../shared/bank-recipient';
import { nameMatchScore, NAME_MATCH_AUTO } from '../shared/name-match';
import { bankNameToCheck } from '../shared/payout-name';
import { computeTrust, refreshTrust } from '../shared/trust';
import { submitDealRating } from '../shared/deal-rating';
import { createActivityRecord } from '../shared/activity.utils';
import { complaintNotice, fileComplaint, readComplaint } from '../shared/complaint';
import { v6Action } from './v6-actions';
import { enterServiceCode, showServiceCode } from '../shared/service-code';
import { PAY_CODE_ACTIONS, payCodeAction, startPayCode } from '../shared/pay-code-actions';
import { SELLER_CASH_ACTIONS, sellerCashAction } from '../shared/seller-cash-actions';
import { BRING_ACTIONS, bringAction } from '../shared/bring-buyers';
import { feeOfferFor, nextProposedLevel, proposedLevel } from '../shared/proposals';
import { payCodeAmountAllowed, payCodeBand, payCodeMaxPerBuyer, payCodeOpen } from '../shared/pay-code-guard';
import { linkChannel } from '../shared/link-sales';
import { answerPayer, parsePaymentIssue, paymentIssueView } from '../shared/payment-issue';
import { tellSellerNameCheckDone } from '../shared/deal-nudges';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const ALPHA = 'abcdefghjkmnpqrstuvwxyz23456789';
const rand = (n: number, alpha = ALPHA) => Array.from({ length: n }, () => alpha[randomInt(0, alpha.length)]).join('');
const CODE = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const shortCode = () => { const c = rand(12, CODE); return `${c.slice(0, 4)}-${c.slice(4, 8)}-${c.slice(8)}`; };
const MIN_WITHDRAW = 500; // smallest withdrawal; older welcome-bonus credits (₦500) can still be withdrawn on their own
const MAX_OPEN_LINK_AMOUNT = 500_000;
const OPEN_LINK_ACCEPT_MS = RULES.cancellation.openLinkAcceptMs;
const LOOKUPS_PER_HOUR = 30;
/** A reply that proves the provider created no transfer: a rejected request, or an explicit failure with no transfer in it. */
const withdrawalRefused = (status: number, body: any) =>
  ([400, 401, 403, 404, 422].includes(status) || (status >= 200 && status < 300 && body?.status === 'failed')) && !body?.data?.id;
/** The customer's in-app chats that are still shown, newest first. WhatsApp conversations are answered on WhatsApp. */
const inAppThreads = async (userId: string) => (await listAll((nextToken) => client.models.SupportThread.list({ filter: { userId: { eq: userId } }, nextToken })))
  .filter(x => x.userId === userId && x.channel !== 'WHATSAPP' && !x.archivedAt)
  .sort((a, b) => (b.createdAt ?? '').localeCompare(a.createdAt ?? ''));

/**
 * growthAction(action, payload) — v2–v4 features that previously had TODOs.
 *  referralSummary · withdrawReferral · createPaymentLink · myPaymentLinks · setPaymentLinkActive · createAgreementFromLink
 *  activePromo · walletWaitlist · submitRating · revokeLink · regenerateLink · supportThread · supportSend · supportEscalate
 */
export const handler: Schema['growthAction']['functionHandler'] = async (event) => {
  const { sub } = caller(event);
  const p = typeof event.arguments.payload === 'string' ? JSON.parse(event.arguments.payload) : (event.arguments.payload ?? {});
  const now = new Date().toISOString();
  const out = (v: unknown) => JSON.stringify(v);
  const { data: me } = await client.models.User.get({ id: sub });
  if (!me) fail('USER_NOT_FOUND');

  switch (event.arguments.action) {
    // Notices the team has posted for every customer (banks, payouts, codes or couriers are slow).
    case 'serviceNotices': return out({ notices: activeNotices(await listAll<any>(nextToken => client.models.ServiceNotice.list({ limit: 200, nextToken }))) });
    case 'scamCheck': return out(await scamCheck(client, { sub }, p.q));
    // Proposals (RULES.proposals, off until the owner turns them on). Fee-2: the buyer's free-deal line at checkout.
    case 'feeOffer': {
      const { data: a } = await client.models.Agreement.get({ id: String(p.agreementId ?? '') });
      if (!a || !(a.participants ?? []).includes(sub) && a.senderId !== sub) fail('NOT_FOUND', 'We could not find that deal.');
      const buyer = a!.senderId ?? (a!.initiatorRole === 'RECIPIENT' ? sub : null);
      if (buyer !== sub) return out({ offer: null });
      return out({ offer: await feeOfferFor(client, { ...a!, senderId: sub }) });
    }
    // Back-5: the proposed level, from deals finished and Trust Score, and what's left to the next one.
    case 'proposedLevel': {
      const L = RULES.proposals.levelPerks;
      if (!L.on) return out({ on: false });
      const deals = Number(me!.completedCount ?? 0), trust = me!.trustScore ?? null;
      const level = proposedLevel(deals, trust);
      return out({ on: true, level: level?.level ?? null, deals, trust, next: nextProposedLevel(deals, trust),
        levels: L.levels.map(l => ({ level: l.level, deals: l.deals, trust: l.trust })), minDeal: L.minDeal, samePersonPerYear: L.samePersonPerYear });
    }
    case 'reorderInfo': return out(await reorderInfo(client, sub, p));
    case 'buyAgain': return out(await buyAgain(client, sub, p));
    case 'payAgain': return out(await payAgain(client, sub, p));
    // Back-3-Reminders "Dates you might want": from the caller's own finished shop orders, off when they turned suggestions off.
    case 'reminderSuggestions': return out(await reminderSuggestionsFor(client, me, sub));
    case 'scamReport': return out(await addScamReport(client, sub, p));
    case 'nearbyVoiceParse': return out(await parseSpokenSearch(sub, p));
    // Ava: the words so far while the buyer is still speaking, then one call per turn that hears the words and replies.
    case 'voicePreview': return out({ text: await previewSpeech(p.audio, { sub }) });
    case 'avaTurn': {
      const typed = typeof p.text === 'string' ? p.text.replace(/\s+/g, ' ').trim().slice(0, 200) : '';
      const { text, unsure } = typed ? { text: typed, unsure: false } : await hearSpeech(p.audio, { sub });
      if (text.length < 2) return out({ text: '', unsure: false, product: '' });
      const turn = await avaTurn(sub, text, p);
      // Ava's follow-up comes back already spoken, so it plays without a second call.
      return out({ text, unsure, ...turn, voice: turn.reply ? await avaVoice(turn.reply) : null });
    }
    // Ava's own lines ("Hi, I'm Ava", what she found) in her voice. Null tells the app to use the phone's voice.
    case 'avaSay': {
      const line = sayable(p.text);
      if (!line || !(await withinRateLimit('avaSay', sub, AVA_VOICE.sayPerUserDay, 86_400))) return out({ voice: null });
      return out({ voice: await avaVoice(line) });
    }
    // Older app versions asked for fixed questions here; they now go straight to the search.
    case 'avaQuestions': return out({ details: [] });
    // Ava checks shops outside Cleer (their website, and Meta pages once approved) for the exact product.
    case 'shopProducts': return out(await shopProducts(sub, p));
    case 'voiceSearch': {
      const { text, unsure } = await hearSpeech(p.audio, { sub });
      if (text.length < 2) return out({ text: '', product: '', city: null, unsure: false });
      // An answer to one of Ava's questions (a place, yes or no, a detail) is not a new product request.
      if ((VOICE_EXPECT as readonly string[]).includes(p.expect)) return out(spokenAnswer(text, unsure, p.expect));
      return out({ text, unsure, ...(await parseSpokenSearch(sub, { text })) });
    }
    case 'nearbySearch':
      // Each search can cost a paid places lookup and many table reads: the same hourly allowance as a signed-out visitor.
      if (!(await withinRateLimit('nearbySearch', sub, 120, 3600))) fail('TOO_MANY', 'Too many searches. Try again in a little while.');
      {
        const found: any = await nearbySearch(client, p, true);
        // Cleer can ask a shop for the buyer only when that is switched on here and Google gave the shop's mobile number.
        const asks = new ShopAskStore();
        const cleerAsks = !!(await asks.template());
        if (cleerAsks) await asks.rememberShops(found.businesses);
        return out({ ...found, cleerAsks });
      }
    case 'productRequestAskForMe':
      return out(await askShopForBuyer(client, sub, p, {
        store: new ShopAskStore(), limit: withinRateLimit,
        send: async ask => {
          const fn = process.env.WHATSAPP_ASSISTANT_FUNCTION;
          if (!fn) throw new Error('NOT_READY');
          await new LambdaClient({}).send(new InvokeCommand({ FunctionName: fn, InvocationType: 'Event', Payload: Buffer.from(JSON.stringify({ kind: 'shopAsk', ...ask })) }));
        },
      }));
    // The seller's WhatsApp desk (prototype v2 ws7–ws10): offers to answer, buyer chats and taking one over, paid
    // WhatsApp orders. Run by the WhatsApp assistant (shared/wa-bot/shop-desk.ts) for this signed-in seller only.
    case 'waSellerDesk': {
      const fn = process.env.WHATSAPP_ASSISTANT_FUNCTION;
      if (!fn) fail('NOT_READY', 'WhatsApp selling isn’t switched on yet.');
      const { op, ...rest } = p ?? {};
      const r = await new LambdaClient({}).send(new InvokeCommand({ FunctionName: fn, InvocationType: 'RequestResponse',
        Payload: Buffer.from(JSON.stringify({ kind: 'sellerDesk', userId: sub, op: String(op ?? ''), payload: rest })) }));
      const body = JSON.parse(Buffer.from(r.Payload ?? []).toString('utf8') || 'null');
      if (r.FunctionError) {
        const m = typeof body?.errorMessage === 'string' ? body.errorMessage : '';
        throw new Error(/^[A-Z_]+\|.{1,200}$/s.test(m) ? m : 'TRY_AGAIN|That didn’t go through. Try again.');
      }
      if (body && typeof body === 'object' && 'result' in body) fail('NOT_READY', 'WhatsApp selling isn’t switched on yet.');
      return typeof body === 'string' ? body : out(body);
    }
    // Find a product: the shops a buyer asked (from their own WhatsApp, or by Cleer for them), and what each answered.
    case 'productRequests':
    case 'productRequestShop':
    case 'productRequestClose':
      return out(await productRequestAction(client, sub, event.arguments.action, p));
    case 'wantedNearMe':
    case 'wantedAcceptOffer':
    case 'wantedDeclineOffer':
      return out(await productRequestAction(client, sub, event.arguments.action, p));
    // A post tells up to 30 shops, and an offer tells the buyer: both are limited so neither can be used to spam.
    case 'wantedPost': {
      if (!(await withinRateLimit('wantedPost', sub, 5, 86400))) fail('TOO_MANY', 'You have posted enough requests today. Try again tomorrow.');
      return out(await productRequestAction(client, sub, 'wantedPost', p));
    }
    case 'wantedOffer': {
      if (!(await withinRateLimit('wantedOffer', sub, 40, 86400))) fail('TOO_MANY', 'You have sent enough offers today. Try again tomorrow.');
      return out(await productRequestAction(client, sub, 'wantedOffer', p));
    }
    case 'productRequestAsk': {
      if (!(await withinRateLimit('productRequestAsk', sub, 60, 3600))) fail('TOO_MANY', 'Too many requests. Try again in a little while.');
      return out(await productRequestAction(client, sub, 'productRequestAsk', p));
    }
    // ---------------- v1: reminders + activity read state ----------------
    case 'setAgreementOptions': {
      const { data: ag } = await client.models.Agreement.get({ id: p.agreementId });
      if (!ag || ag.initiatorId !== sub) fail('NOT_FOUND');
      if (ag!.status !== 'DRAFT') fail('TOO_LATE', 'These can only be set when creating the agreement.');
      await client.models.Agreement.update({ id: ag!.id, ...agreementOptionsPatch(p) as any, lastUpdatedBy: sub });
      // The invitee is told when the agreement is published (client-write), not while it is still a draft.
      return out({ ok: true });
    }

    // Signed-in only, limited per user, and only a masked name: enough to confirm who you are paying.
    case 'lookupRecipient': {
      const digits = String(p.phone ?? '').replace(/\D/g, '');
      const national = digits.startsWith('234') ? digits.slice(3) : digits.replace(/^0/, '');
      if (national.length !== 10) fail('INVALID_PHONE', 'Enter a 10-digit Nigerian number.');
      // Shared across all instances, so the limit holds at scale and phone numbers can't be enumerated.
      if (!(await withinRateLimit('lookupRecipient', sub, LOOKUPS_PER_HOUR, 3600))) fail('TOO_MANY', 'Too many lookups. Try again in an hour.');
      const { data } = await client.models.User.userByPhone({ phoneNumber: `+234${national}` });
      const u = data?.find(discoverableByPhone);
      if (!u) return out({ found: false });
      if (u.id === sub) fail('SELF', 'That’s your own number.');
      return out({ found: true, name: maskedPayeeName(u), trustScore: u.trustScore ?? null, completedCount: u.completedCount ?? 0,
        lostDisputes: u.lostDisputes ?? 0, memberSince: u.createdAt ? String(u.createdAt).slice(0, 10) : null, verified: u.kycTier === 'NIN' || u.kycTier === 'BUSINESS',
        // The seller check before paying: a registered business, and stars once others can see them.
        business: u.kycTier === 'BUSINESS', ...shownRating(u) });
    }

    // Pay to a bank account: shared with the WhatsApp assistant (shared/bank-recipient.ts).
    case 'bankRecipientLookup': {
      // The Flutterwave keys are read from process.env: only this environment's pair is set (resource.ts, 4 KB cap).
      const businessEnv = env.AMPLIFY_DATA_BUSINESS_ENV!;
      return out(await bankRecipientLookup(client, sub, p, { businessEnv, token: () => getAccessToken({
        clientId: businessEnv === 'prod' ? process.env.FLW_PROD_CLIENT_ID! : process.env.FLW_SANDBOX_CLIENT_ID!,
        clientSecret: businessEnv === 'prod' ? process.env.FLW_PROD_CLIENT_SECRET! : process.env.FLW_SANDBOX_CLIENT_SECRET!, businessEnv }) }));
    }

    case 'sendReminder':
      return out(await sendPendingAgreementReminder(client, sub, p.agreementId, me!.firstName));
    case 'paymentLinkReminderSettings':
      return out({ enabled: me!.paymentLinkReminders === true });
    case 'setPaymentLinkReminders': {
      if (typeof p.enabled !== 'boolean') fail('INVALID_SETTING', 'Choose whether Cleer should send a reminder.');
      const result = await client.models.User.update({ id: sub, paymentLinkReminders: p.enabled });
      if (result.errors?.length || !result.data) fail('SAVE_FAILED', 'We could not save this setting. Try again.');
      return out({ enabled: result.data!.paymentLinkReminders === true });
    }
    case 'bookingReminderSettings':
      return out({ enabled: me!.bookingReminders === true });
    case 'setBookingReminders': {
      if (typeof p.enabled !== 'boolean') fail('INVALID_SETTING', 'Choose whether Cleer should send booking reminders.');
      const result = await client.models.User.update({ id: sub, bookingReminders: p.enabled });
      if (result.errors?.length || !result.data) fail('SAVE_FAILED', 'We could not save this setting. Try again.');
      return out({ enabled: result.data!.bookingReminders === true });
    }
    // Svc-6: the customer's 4-digit service code (shared/service-code.ts). Shown only to the customer; the seller types it.
    case 'serviceCode':
      return out(await showServiceCode(client, sub, p.agreementId, env.HANDOVER_CODE_KEY));
    case 'enterServiceCode': {
      if (!(await withinRateLimit('serviceCode', sub, 20, 3600))) fail('TOO_MANY', 'Too many tries. Wait a while and try again.');
      return out(await enterServiceCode(client, sub, p, env.HANDOVER_CODE_KEY));
    }
    case 'completionFollowupSettings':
      return out({ enabled: me!.completionFollowups === true });
    case 'setCompletionFollowups': {
      if (typeof p.enabled !== 'boolean') fail('INVALID_SETTING', 'Choose whether to send receipts and rating requests.');
      const result = await client.models.User.update({ id: sub, completionFollowups: p.enabled });
      if (result.errors?.length || !result.data) fail('SAVE_FAILED', 'We could not save this setting. Try again.');
      return out({ enabled: result.data.completionFollowups === true });
    }
    case 'markActivitiesRead': {
      const unread = (await listAll((nextToken) => client.models.Activity.listActivitiesByUser({ userId: sub }, { filter: { isRead: { ne: true } }, nextToken })))
        .filter(a => a.userId === sub && a.isRead !== true);
      for (let i = 0; i < unread.length; i += 25) {
        const results = await Promise.all(unread.slice(i, i + 25).map(a => client.models.Activity.update({ id: a.id, isRead: true })));
        if (results.some(r => r.errors?.length)) fail('SAVE_FAILED', 'We could not mark everything as read. Try again.');
      }
      return out({ ok: true, count: unread.length });
    }

    // ---------------- Onboarding (call once after sign-up) ----------------
    case 'onboard': {
      // No fee-free first deal any more: Cleer never pays a deal's payment fee. Onboarding only binds the referral.
      const code = String(p.referralCode ?? '').trim().toUpperCase();
      const boundCode = me.referredByCode || code;
      // A code attaches only to a new account (7 days, no completed deal), never later to an established one.
      if (boundCode && (me.referredByCode || mayBindReferral(me))) {
        const referrers = await usersWithReferralCode(client, boundCode);
        const referrer = referrers.length === 1 ? referrers[0] : null;
        if (referrer && referrer.id !== sub) {
          const previous = await listAll((nextToken) => client.models.Referral.referralsByCode({ code: boundCode }, { nextToken }));
          if (!previous.some(r => r.refereeId === sub)) await bindReferral(client, { id: `REFEREE-${sub}`, referrerId: referrer.id, refereeId: sub, code: boundCode,
            status: 'JOINED', rewardAmount: 1000, refereeDiscount: 500, participants: [referrer.id, sub], createdAt: now });
        }
      }
      return out({ ok: true });
    }

    // ---------------- Referrals ----------------
    case 'referralSummary': {
      const code = await ensureReferralCode(client, me, sub);
      const refs = await listAll((nextToken) => client.models.Referral.referralsByReferrer({ referrerId: sub }, { sortDirection: 'DESC', nextToken }));
      const names = await Promise.all(refs.map(async r => r.refereeId ? (await client.models.User.get({ id: r.refereeId })).data?.firstName ?? 'Friend' : 'Invited friend'));
      return out({
        code, earned: me.referralBalance ?? 0,
        pending: refs.filter(r => r.status === 'JOINED').reduce((sum, r) => sum + (r.rewardAmount ?? 1000), 0),
        referrals: refs.map((r, i) => ({ name: names[i], status: r.status, qualifyingAmount: r.qualifyingAmount, joinedAt: r.createdAt })),
      });
    }
    case 'withdrawReferral': {
      assertPaymentsAvailable();
      const amount = me.referralBalance ?? 0;
      if (amount < MIN_WITHDRAW) fail('BELOW_MINIMUM', `You can withdraw from ₦${MIN_WITHDRAW.toLocaleString()}.`);
      // Rewards are paid by Cleer: only a verified person with a confirmed phone, in good standing, may take them out.
      const blocked = withdrawBlock(me);
      if (blocked) fail(blocked === 'IDENTITY_REQUIRED' || blocked === 'PHONE_NOT_VERIFIED' ? 'REWARD_VERIFY_FIRST' : 'WITHDRAWAL_NOT_ALLOWED',
        blocked === 'PHONE_NOT_VERIFIED' ? 'Confirm your phone number, then withdraw your rewards.'
          : blocked === 'IDENTITY_REQUIRED' ? 'Verify your ID (NIN or BVN), then withdraw your rewards.'
          : blocked === 'PAYOUT_HOLD' ? 'Your first withdrawal opens soon. Please try again later.'
          : 'Withdrawals are paused on this account. Chat with support.');
      const businessEnv = env.AMPLIFY_DATA_BUSINESS_ENV!;
      let token: string;
      try {
        token = await getAccessToken({ clientId: businessEnv === 'prod' ? process.env.FLW_PROD_CLIENT_ID! : process.env.FLW_SANDBOX_CLIENT_ID!, clientSecret: businessEnv === 'prod' ? process.env.FLW_PROD_CLIENT_SECRET! : process.env.FLW_SANDBOX_CLIENT_SECRET!, businessEnv });
      } catch { return fail('TRY_AGAIN', 'Please try again.'); }
      const dests = (await listAll((nextToken) => client.models.PayoutDestination.payoutDestinationsByUser({ userId: sub }, { nextToken }))).filter(d => d.userId === sub && (d.currency ?? 'NGN') === 'NGN');
      const legal = `${me.legalFirstName} ${me.legalLastName}`;
      // The bank's own name for the account, not the name typed in the app, must match the verified name.
      let dest: (typeof dests)[number] | undefined;
      for (const d of dests) {
        const bankName = bankNameToCheck(await resolveAccountName(d.accountNumber, d.bankCode, token, businessEnv).catch(() => ''), d.accountName, businessEnv);
        if (bankName && nameMatchScore(legal, bankName) >= NAME_MATCH_AUTO) { dest = d; break; }
      }
      if (!dest) fail('NO_PAYOUT_ACCOUNT', 'Add a payout bank account in your own name first.');
      // A newly saved bank account waits before money goes to it, by the same rule as a sale's payout
      // (new-bank-hold.ts): any newly saved account waits RULES.payouts.newBankHoldMs; one saved after a password
      // reset waits RULES.payouts.changedBankHoldMs.
      // A wait that staff ended (payout.releaseNewBankHold) is honoured. What cannot be read counts as the longer wait.
      const waitEnds = await newBankHoldAfterResetCheck(dest, sub, (id) => passwordResetAtMs(id, releaseStore.current),
        (error) => console.error('referral withdrawal: new bank wait check failed', { sub, error }), Date.now(), undefined, () => isFirstBank(client, sub, dest));
      if (waitEnds > Date.now()) {
        const hours = Math.max(1, Math.ceil((waitEnds - Date.now()) / 3_600_000));
        fail('NEW_BANK_WAIT', `You added this bank account recently. To keep your money safe, you can withdraw to it in about ${hours} ${hours === 1 ? 'hour' : 'hours'}.`);
      }
      // The bank charges to send money out and Cleer does not carry it: the whole balance leaves, the transfer is the
      // balance less the charge, and the withdrawal keeps both figures.
      const sendCost = payoutSendCost(amount);
      const sentAmount = Math.round((amount - sendCost) * 100) / 100;
      if (!(sentAmount > 0)) fail('BELOW_MINIMUM', `The bank transfer charge is ${plainMoney(sendCost, 'NGN')}, so there is nothing to send yet. Withdraw when your balance is higher.`);
      const reference = `REF-${randomUUID()}`;
      const w = { id: reference, userId: sub, amount, sendCost, sentAmount, reference, status: 'PENDING', participants: [sub], createdAt: now };
      if (!(await claimWithdrawal(client, w))) fail('TRY_AGAIN', 'Please try again.');
      const pending = async () => {
        // A timeout can mean the bank accepted the transfer. Hold it for reconciliation instead of enabling a second withdrawal.
        await client.models.ReferralWithdrawal.update({ id: w.id, failureReason: 'Provider confirmation pending; reconciliation required.' });
        try {
          await client.models.ExceptionCase.create({ kind: 'PAYOUT_FAILED', severity: 'MEDIUM', status: 'OPEN', userId: sub, createdAt: now,
            summary: `Rewards withdrawal ${reference} of ₦${amount.toLocaleString()} (₦${sentAmount.toLocaleString()} sent after a ₦${sendCost.toLocaleString()} bank transfer charge) has no provider confirmation`,
            suggestedAction: 'Look up the transfer by this reference with the payment provider. If it was not sent, restore the full rewards balance; if it was, mark the withdrawal successful.' });
        } catch (e) { console.error('referral withdrawal alert failed', { reference, e }); }
        return out({ ok: true, message: 'Your withdrawal is awaiting provider confirmation. It is recorded and will not be sent twice.' });
      };
      // Nothing was sent, so the balance goes back. If the balance cannot be restored the claim stays pending for staff: never a second payout.
      const notSent = async (reason: string) => {
        console.error('referral withdrawal not sent', { reference, reason });
        try {
          await client.models.ReferralWithdrawal.update({ id: w.id, failureReason: reason.slice(0, 300) });
          await settleWithdrawal(client, w, false);
        } catch (e) { console.error('referral withdrawal could not be restored', { reference, e }); return pending(); }
        return fail('WITHDRAWAL_FAILED', 'We could not send your rewards to your bank, so they are back in your balance. Please try again shortly.');
      };
      let res: Response, body: any;
      try {
        const headers: Record<string, string> = { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', 'X-Idempotency-Key': reference };
        if (businessEnv !== 'prod') headers['X-Scenario-Key'] = 'scenario:successful';
        res = await fetch(`${getBaseUrl(businessEnv)}/direct-transfers`, { method: 'POST', headers, body: JSON.stringify({ action: 'instant', type: 'bank', reference,
          payment_instruction: { source_currency: 'NGN', destination_currency: 'NGN', amount: { applies_to: 'destination_currency', value: sentAmount }, recipient: { bank: { account_number: dest!.accountNumber, code: dest!.bankCode } } } }),
          // 30 s Lambda: the reads, token and name check come first. No answer in 12 s is "pending", never a refusal.
          signal: AbortSignal.timeout(12_000) });
        body = await res.json().catch(() => ({}));
      } catch { return pending(); }
      // The provider refused the request outright, so no transfer exists. Anything less certain stays pending.
      if (withdrawalRefused(res.status, body)) return notSent(`Provider refused: ${body?.error?.message ?? body?.message ?? `HTTP ${res.status}`}`);
      if (!res.ok) return pending();
      try {
        const updated = await client.models.ReferralWithdrawal.update({ id: w.id, flutterwaveId: body.data?.id });
        if (updated.errors?.length) throw new Error('Could not persist transfer reference');
        if (['SUCCESSFUL', 'SUCCEEDED', 'COMPLETED'].includes(String(body.data?.status).toUpperCase())) await settleWithdrawal(client, w, true);
      } catch { return pending(); }
      const message = sendCost > 0
        ? `${plainMoney(sentAmount, 'NGN')} sent to your bank account. ${plainMoney(sendCost, 'NGN')} bank transfer charge taken.`
        : `${plainMoney(sentAmount, 'NGN')} sent to your bank account.`;
      return out({ ok: true, message, amount, sent: sentAmount, sendCost, bankName: dest!.bankName });
    }

    // ---------------- Payment links ----------------
    case 'myPaymentLinks': {
      const { data } = await client.models.PaymentLink.paymentLinksByOwner({ ownerId: sub }, { sortDirection: 'DESC', limit: 200 });
      return out(data);
    }
    case 'createPaymentLink': {
      const title = String(p.title ?? '').trim();
      if (title.length < 3) fail('INVALID_TITLE', 'Add a title.');
      const amount = p.amount == null ? null : Number(p.amount);
      const monthlyRetainer = p.monthlyRetainer === true;
      if (amount != null && (!Number.isFinite(amount) || amount < 100)) fail('INVALID_AMOUNT', 'Minimum ₦100.');
      if (monthlyRetainer && amount == null) fail('INVALID_AMOUNT', 'Set a fixed monthly price for the retainer.');
      // Links read cleerpayments.com/p/tunde8k2/…: the same short code as the referral code.
      const handle = (await ensureReferralCode(client, me, sub)).toLowerCase().replace(/[^a-z0-9]/g, '');
      const slug = `${title.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 24)}-${rand(4)}`;
      // Courier delivery needs a fixed price for physical goods, a pickup address and a packed weight.
      // What the buyer pays for decides how the deal is protected (a delivery to check, or work to approve).
      // Older apps send nothing and only made goods links.
      if (p.category != null && !['physical_goods', 'service_work'].includes(p.category)) fail('INVALID_CATEGORY', 'Choose a product or a service.');
      if (monthlyRetainer && p.category === 'physical_goods') fail('INVALID_CATEGORY', 'A monthly retainer is for a service.');
      const category: string = monthlyRetainer ? 'service_work' : p.category ?? 'physical_goods';
      let courier: Record<string, unknown> = {};
      if (p.deliveryEnabled === true) {
        if (amount == null || monthlyRetainer || category !== 'physical_goods') fail('COURIER_NOT_OFFERED', 'Courier delivery is for links with a fixed price for physical goods.');
        courier = { deliveryEnabled: true, pickupPlace: JSON.stringify(cleanPickup(p.pickup)), weightKg: cleanParcel(p).weightKg };
      }
      const { data, errors } = await client.models.PaymentLink.create({ ownerId: sub, handle, slug, title, amount, category, monthlyRetainer, ...courier, active: true, views: 0, paidCount: 0, participants: [sub], createdAt: now } as any);
      if (errors?.length || !data) fail('SAVE_FAILED', 'We could not create this link. Try again.');
      // Every new link gets a pay code, which opens once the checks in shared/pay-code-guard.ts pass.
      return out(await startPayCode(client, me, sub, data, now));
    }
    case 'payCodeStatus':
    case 'turnOnPayCode':
    case 'payCodeChallenge':
    case 'submitPayCodeProof':
    case 'setPayCodePhotos':
    case 'watchPayCode':
      return out(await payCodeAction(client, me, sub, event.arguments.action as (typeof PAY_CODE_ACTIONS)[number], p, now));
    case 'moneyComing':
    case 'payoutFailure':
    case 'retryPayout':
      return out(await sellerCashAction(client, me, sub, event.arguments.action as (typeof SELLER_CASH_ACTIONS)[number], p, now));
    case 'bringStatus':
    case 'bringCustomers':
    case 'bringTell':
    case 'bringNudge':
      return out(await bringAction(client, me, sub, event.arguments.action as (typeof BRING_ACTIONS)[number], p, now));
    case 'setPaymentLinkActive': {
      const { data: l } = await client.models.PaymentLink.get({ id: p.id });
      if (!l || l.ownerId !== sub) fail('NOT_FOUND');
      if (typeof p.active !== 'boolean') fail('INVALID_SETTING', 'Choose whether the link should accept payments.');
      const { data, errors } = await client.models.PaymentLink.update({ id: l!.id, active: p.active });
      if (errors?.length || !data) fail('SAVE_FAILED', 'We could not update this link. Try again.');
      return out(data);
    }
    case 'retainerReminderStatus':
    case 'startRetainerReminder':
    case 'stopRetainerReminder':
      return out(await retainerReminderAction(client, me, event.arguments.action, p.linkId));
    case 'resumeLinkCheckout': {
      const id=checkoutRequestId(sub,'LINK',p.linkId,p.requestId);
      const a=await existingCheckout(client,id,sub,'LINK',p.linkId);
      return out({id:a?.id??null});
    }
    case 'createAgreementFromLink': {
      const requestId=checkoutRequestId(sub,'LINK',p.linkId,p.requestId);
      const resumed=await existingCheckout(client,requestId,sub,'LINK',p.linkId);
      if(resumed)return out({id:resumed.id});
      const { data: l } = await client.models.PaymentLink.get({ id: p.linkId });
      if (!l || !l.active) fail('UNAVAILABLE', 'This link is no longer active.');
      if (l!.ownerId === sub) fail('OWN_LINK', 'You can’t pay your own link.');
      const seller = await client.models.User.get({ id: l.ownerId });
      if (seller.errors?.length || !sellerMayAcceptOrders(seller.data)) fail('UNAVAILABLE', 'This seller cannot take payments right now.');
      // A pay code that is still being checked, or was paused after reports, takes no money.
      if (!payCodeOpen((l as any).guardState)) fail('PAY_CODE_NOT_OPEN', 'This pay code isn’t open yet. Nobody can pay into it until Cleer has checked it.');

      const openAmount = l!.amount == null;
      const amount = l!.amount ?? Number(p.amount);
      if(!openAmount&&p.expectedAmount!=null&&(!Number.isFinite(p.expectedAmount)||p.expectedAmount!==amount))fail('PRICE_CHANGED','The price changed. Refresh the link and review the new total.');
      if (!Number.isFinite(amount) || amount < 100) fail('INVALID_AMOUNT', 'Enter an amount of at least ₦100.');
      if (openAmount && amount > MAX_OPEN_LINK_AMOUNT) {
        fail('OPEN_LINK_LIMIT', 'This link can take up to ₦500,000. Ask the seller for a link with the price already set.');
      }
      // Links with a pay code take at most the seller's band limit from one buyer (RULES.payCodes.bands).
      if ((l as any).guardState != null) {
        const max = payCodeMaxPerBuyer(payCodeBand({ trust: seller.data?.trustScore, completed: seller.data?.completedCount }));
        if (!payCodeAmountAllowed(amount, max)) fail('PAY_CODE_LIMIT', `This seller can take up to ${plainMoney(max ?? 0, 'NGN')} from one buyer on this code.`);
      }
      const purpose = typeof p.purpose === 'string' ? p.purpose.trim() : '';
      if (openAmount && (purpose.length < 4 || purpose.length > 80)) {
        fail('PAYMENT_PURPOSE_REQUIRED', 'Tell the seller what the payment is for in 4 to 80 characters.');
      }
      const period = l!.monthlyRetainer === true ? retainerPeriod(now) : null;
      if (period && (openAmount || p.retainerMonth !== period.month)) {
        fail('RETAINER_MONTH_CHANGED', 'Refresh the link to see the current month before you pay.');
      }
      const id = period ? retainerAgreementId(l!.id, sub, period.month) : requestId;
      const existingRetainer = async () => {
        if (!id) return null;
        if (!period) return existingCheckout(client,id,sub,'LINK',p.linkId);
        const existing = await client.models.Agreement.get({ id });
        if (existing.errors?.length) fail('CHECKOUT_UNAVAILABLE', 'We could not check your retainer. Try again.');
        const a = existing.data;
        if (a && (a.senderId !== sub || a.recipientId !== l!.ownerId || a.paymentLinkId !== l!.id)) fail('CHECKOUT_UNAVAILABLE');
        return a;
      };
      const existing = await existingRetainer();
      if (existing) return out({ id: existing.id });
      await assertNotBlocked(client, sub, l!.ownerId);
      const dest = await sellerPayoutDestination(client, l!.ownerId);
      if (!dest) fail('SELLER_NO_PAYOUT', 'The seller hasn’t set up payouts yet.');
      // A courier price the buyer chose goes on in this same write. If it has expired, no deal is made.
      const courier = p.quoteToken == null ? {} : quoteCommitFields(env.HANDOVER_CODE_KEY, p.quoteToken, {
        contexts: [{ k: 'paymentLink', id: l!.id }], buyer: sub, seller: l!.ownerId, pickup: storedPlace((l as any).pickupPlace), itemNgn: amount, weightKg: (l as any).weightKg,
        // As soon as possible, or a day and time window the buyer picked (shared/delivery-commit.ts).
        when: p.deliveryWhen,
      }).fields;
      if (p.quoteToken != null && (openAmount || period || !(l as any).deliveryEnabled)) fail('COURIER_NOT_OFFERED', 'This link does not offer courier delivery.');
      const { data: ag, errors } = await client.models.Agreement.create({
        ...(id ? {id} : {}), ...(period ? { retainerMonth: period.month, deliverBy: period.dueAt } : {}),
        shortCode: shortCode(), amount, ...courier, currency: 'NGN', disbursementType: 'ONE_TIME', category: l!.category ?? 'physical_goods', description: period ? `${l!.title} · ${period.month}` : openAmount ? purpose : l!.title,
        participants: [sub, l!.ownerId], initiatorId: sub, initiatorRole: 'SENDER', senderId: sub, recipientId: l!.ownerId,
        recipientAccountNumber: dest!.accountNumber, recipientBankCode: dest!.bankCode,
        ...(openAmount
          ? { status: 'AWAITING_RECIPIENT' as const, acceptBy: new Date(Date.parse(now) + OPEN_LINK_ACCEPT_MS).toISOString() }
          : { status: 'AWAITING_FUNDING' as const, ...preAccepted(Date.parse(now)), ...(period ? { payBy: period.endsAt } : {}) }),
        // The buyer can then see a courier price for this deal and add it before paying.
        ...((l as any).deliveryEnabled && !openAmount && !period && (l as any).pickupPlace && (l as any).weightKg > 0
          ? { deliveryPickup: (l as any).pickupPlace, deliveryParcel: JSON.stringify({ weightKg: (l as any).weightKg }), deliveryParcelConfirmed: true } : {}),
        paymentLinkId: l!.id, paymentLinkChannel: linkChannel(p.channel), lastUpdatedBy: sub, createdAt: now,
      } as any);
      if (errors?.length || !ag) {
        console.warn('CHECKOUT_CREATE_FAILED', JSON.stringify((errors ?? []).map((e: any) => ({ type: e.errorType, message: String(e.message ?? '').slice(0, 300), path: e.path }))));
        const concurrent = await existingRetainer();
        if (concurrent) return out({ id: concurrent.id });
        fail('CHECKOUT_UNAVAILABLE', 'We could not start this agreement. Please try again.');
      }
      return out({ id: ag.id }); // paidCount is incremented when FUNDED (see HANDOFF: flutterwave-webhook)
    }

    // ---------------- Promos / wallet ----------------
    case 'activePromo': {
      // Fee-free promos (first deal, win-back, exit offer) are retired: every deal's fee is paid by the buyer or the
      // seller. Kept so older apps get a clean "nothing on offer" instead of an error.
      return out(null);
    }
    case 'walletWaitlistStatus':
    case 'walletWaitlist': {
      const list = client.models.WalletWaitlist;
      const current = await list.get({ id: sub });
      if (current.errors?.length) fail('WALLET_WAITLIST_UNAVAILABLE', 'Could not check the wallet waitlist. Try again.');
      if (current.data || event.arguments.action === 'walletWaitlistStatus') {
        return out({ joined: !!current.data });
      }
      try {
        const saved = await list.create({ id: sub, createdAt: now });
        if (saved.data && !saved.errors?.length) return out({ joined: true });
      } catch { /* Confirm if the write succeeded before returning an error. */ }
      const confirmed = await list.get({ id: sub });
      if (confirmed.data && !confirmed.errors?.length) return out({ joined: true });
      fail('WALLET_WAITLIST_UNAVAILABLE', 'Could not save your request. Try again.');
    }

    // ---------------- Ratings ----------------
    case 'completedDealRatingStatus': {
      const { data: a, errors } = await client.models.Agreement.get({ id: p.agreementId });
      if (errors?.length) fail('LOOKUP_FAILED');
      return out(await completedDealRatingView(client, a, sub, Date.parse(now)));
    }
    case 'submitRating':
      // The rule lives in shared/deal-rating.ts, so a rating sent from WhatsApp ("RATE 5") is the same rating.
      return out(await submitDealRating(client, sub, p, now));

    // ---------------- Link security (v3) ----------------
    case 'linkStatus': {
      const { data: ag } = await client.models.Agreement.get({ id: p.agreementId });
      if (!ag || ag.initiatorId !== sub) fail('NOT_FOUND');
      const { data: ev } = await client.models.LinkEvent.linkEventsByAgreement({ agreementId: ag!.id }, { sortDirection: 'DESC', limit: 50 });
      const label: Record<string, string> = { OPENED: 'Link opened', BLOCKED_WRONG_NUMBER: 'Blocked: different phone number', ACCEPTED: 'Accepted', REVOKED: 'Revoked / regenerated', EXPIRED_ATTEMPT: 'Opened after expiry', REPORTED: 'Reported as suspicious' };
      return out({ lockedToMasked: ag!.invitedPhone ? `${ag!.invitedPhone.slice(0, 7)}•••${ag!.invitedPhone.slice(-2)}` : 'Not locked', locked: !!ag!.invitedPhone, isRevoked: !!ag!.linkRevokedAt,
        events: ev.map(e => ({ label: label[e.type!] ?? e.type, when: e.createdAt })) });
    }
    case 'revokeLink':
    case 'regenerateLink': {
      const { data: ag } = await client.models.Agreement.get({ id: p.agreementId });
      if (!ag || ag.initiatorId !== sub) fail('NOT_FOUND');
      if (!['AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(ag!.status!)) fail('TOO_LATE', 'The other side already joined.');
      const patch = event.arguments.action === 'revokeLink'
        ? { linkRevokedAt: now }
        : { shortCode: shortCode(), linkRevokedAt: null, linkExpiresAt: new Date(Date.now() + 7 * 86_400_000).toISOString(), linkOpenCount: 0 };
      const { data } = await client.models.Agreement.update({ id: ag!.id, ...patch, lastUpdatedBy: sub });
      await client.models.LinkEvent.create({ agreementId: ag!.id, type: 'REVOKED', actorId: sub, participants: ag!.participants, createdAt: now });
      return out(data);
    }

    // ---------------- Support thread (v2) ----------------
    case 'supportThread': {
      const threads = await inAppThreads(sub);
      // A chat staff resolved stays the current chat, so their last reply can be read; writing in it reopens it.
      let t = threads.find(x => x.status !== 'RESOLVED') ?? threads[0];
      // A thread may only point staff at a deal the customer is actually part of.
      const linked = typeof p.agreementId === 'string' ? (await client.models.Agreement.get({ id: p.agreementId })).data : null;
      if (!t) t = (await client.models.SupportThread.create({ userId: sub, status: 'AI', subject: String(p.subject ?? 'Help').slice(0, 200), agreementId: linked && isParticipant(linked, sub) ? linked.id : undefined, participants: [sub], createdAt: now })).data!;
      const { data: msgs } = await client.models.SupportMessage.supportMessagesByThread({ threadId: t.id }, { sortDirection: 'ASC', limit: 200 });
      return out({ thread: t, messages: msgs });
    }
    // Ava's chat is archived, not deleted, after the idle timeout. It archives the user's current chat, and only when Ava
    // is still handling it; a person keeps theirs open. The next Ava chat starts a new thread.
    case 'supportArchive': {
      const t = (await inAppThreads(sub)).find(x => x.status !== 'RESOLVED');
      if (!t || t.status !== 'AI') return out({ archived: false });
      const { errors } = await client.models.SupportThread.update({ id: t.id, archivedAt: now });
      if (errors?.length) fail('CHANGED', 'Could not archive this chat. Try again.');
      return out({ archived: true });
    }
    case 'supportSend': {
      const { data: t } = await client.models.SupportThread.get({ id: p.threadId });
      if (!t || t.userId !== sub || t.channel === 'WHATSAPP') fail('NOT_FOUND');
      if (!String(p.text ?? '').trim() && !p.attachmentKey) fail('EMPTY');
      await assertOwnUploads(client, sub, 'deliveries', p.attachmentKey ? [p.attachmentKey] : []);
      const { data } = await client.models.SupportMessage.create({ threadId: t!.id, sender: 'USER', senderName: me!.firstName, text: String(p.text ?? '').slice(0, 2000) || '[attachment]', attachmentKey: p.attachmentKey, participants: t!.participants, createdAt: now });
      // Ava cannot look at a photo, so one always goes to the team.
      const toStaff = t!.status === 'RESOLVED' || (!!p.attachmentKey && t!.status === 'AI');
      if (toStaff || t!.archivedAt) {
        const queued = await client.models.SupportThread.update({ id: t!.id, archivedAt: null, ...(toStaff ? { status: 'WAITING_HUMAN' as const } : {}) });
        if (queued.errors?.length) fail('SEND_FAILED', 'Your message was saved but could not be passed to our team. Tap Human to reach them.');
        if (p.attachmentKey) await client.models.SupportMessage.create({ threadId: t!.id, sender: 'SYSTEM', text: 'Photo received. A Cleer team member will look at it and reply here.', participants: t!.participants, createdAt: new Date(Date.parse(now) + 1).toISOString() });
      }
      return out(data);
    }
    // The other side of a deal you are in: the same public record a shop page shows, nothing private.
    // The signed-in user's Trust Score changes, newest first. Rows are written by shared/trust.ts; the score is the current value.
    case 'trustHistory': {
      const { data: me } = await client.models.User.get({ id: sub });
      const { data: rows } = await client.models.TrustEvent.listTrustEventsByUser({ userId: sub }, { sortDirection: 'DESC', limit: 50 });
      return out({
        score: me?.trustScore ?? computeTrust(me ?? {}),
        // Your own stars, even below the 3 others need to see them.
        rating: me?.ratingAvg ?? null, ratings: me?.ratingCount ?? 0,
        rows: (rows ?? []).map(r => ({ heading: r.heading, points: r.points, scoreAfter: r.scoreAfter, createdAt: r.createdAt })),
      });
    }
    case 'counterpartyRecord': {
      const { data: ag } = await client.models.Agreement.get({ id: String(p.agreementId ?? '') });
      if (!ag || ![ag.senderId, ag.recipientId].includes(sub)) fail('NOT_FOUND');
      const otherId = ag!.senderId === sub ? ag!.recipientId : ag!.senderId;
      if (!otherId) return out({ found: false });
      const { data: u } = await client.models.User.get({ id: otherId });
      if (!u) return out({ found: false });
      return out({ found: true, trustScore: u.trustScore ?? null, completedCount: u.completedCount ?? 0, lostDisputes: u.lostDisputes ?? 0,
        memberSince: u.createdAt ? String(u.createdAt).slice(0, 10) : null, verified: u.kycTier === 'NIN' || u.kycTier === 'BUSINESS', ...shownRating(u) });
    }
    // A payment that went wrong on this deal, as this person may see it (shared/payment-issue.ts).
    // Profile → Make a complaint: a complaint about Cleer itself becomes a staff case with a number to keep.
    case 'complaint': {
      if (!(await withinRateLimit('complaint', sub, 5, 86400))) fail('TOO_MANY', 'You have sent several complaints today. We will reply to those first.');
      let input;
      try { input = readComplaint(p); } catch (e) { fail(String((e as Error).message), 'Choose what it is about and tell us what happened.'); }
      const filed = await fileComplaint(client, sub, input!);
      const notice = complaintNotice(filed.reference);
      await createActivityRecord(client, sub, 'AGREEMENT', notice.heading, notice.text, filed.agreementId ?? undefined, undefined, undefined, notice.id).catch(() => undefined);
      return out({ reference: filed.reference });
    }
    case 'paymentIssue': {
      const { data: ag } = await client.models.Agreement.get({ id: String(p.agreementId ?? '') });
      if (!ag || ![ag.senderId, ag.recipientId].includes(sub)) fail('NOT_FOUND');
      return out(paymentIssueView(parsePaymentIssue((ag as any).paymentIssue), ag!.senderId === sub ? 'BUYER' : 'SELLER', Date.now()));
    }
    // The buyer says who sent a transfer from an account in another name. Family or their own business lifts the
    // check's own hold (never a hold for another reason); an unknown sender is refunded by staff.
    case 'answerPayerName': {
      const { data: ag } = await client.models.Agreement.get({ id: String(p.agreementId ?? '') });
      if (!ag || ag.senderId !== sub) fail('NOT_FOUND');
      const issue = parsePaymentIssue((ag as any).paymentIssue);
      if (!issue || issue.kind !== 'NAME_CHECK') fail('NO_NAME_CHECK', 'There is nothing to confirm on this payment.');
      let next;
      try { next = answerPayer(issue!, String(p.answer ?? '')); } catch (e) { fail(String((e as Error).message), 'Choose who sent the money.'); }
      const lift = next!.state === 'RESOLVED' && ag!.payoutHold === true && ag!.payoutHoldReason === 'PAYER_NAME_CHECK';
      await client.models.Agreement.update({ id: ag!.id, paymentIssue: JSON.stringify(next), ...(lift ? { payoutHold: false, payoutHoldReason: null } : {}), lastUpdatedBy: sub } as any);
      if (issue!.chargeId) {
        const caseId = `PAYER-NAME-${issue!.chargeId}`;
        const { data: c } = await client.models.ExceptionCase.get({ id: caseId });
        if (c && c.status !== 'RESOLVED') await client.models.ExceptionCase.update({ id: caseId,
          ...(next!.state === 'RESOLVED' ? { status: 'RESOLVED', resolution: `Buyer confirmed the sender (${next!.answer === 'FAMILY' ? 'spouse or family' : 'their business account'}).` }
            : { severity: 'HIGH', suggestedAction: 'The buyer does not know this sender. Refund the payment in full to the account it came from and cancel the deal.' }) } as any);
      }
      // The seller was told the money is held for this check; now they hear how it ended (once per charge).
      await tellSellerNameCheckDone(client, ag, next!.state === 'REFUNDING' ? 'REFUNDING' : 'RESOLVED', issue!.chargeId).catch(() => undefined);
      return out(paymentIssueView(next!, 'BUYER', Date.now()));
    }
    // Large or unusual deals (property, cars, bulk stock) go to a person. This opens a support thread a human picks up.
    case 'bigDealRequest': {
      const amount = Number(p.amount);
      const kind = String(p.kind ?? '').trim().slice(0, 40);
      const note = String(p.note ?? '').trim().slice(0, 500);
      if (!Number.isFinite(amount) || amount < 1_000_000) fail('INVALID_AMOUNT', 'Enter the deal amount. Extra protection starts from ₦1,000,000.');
      if (!kind) fail('INVALID_KIND', 'Choose what the deal is for.');
      if (!(await withinRateLimit('bigDealRequest', sub, 3, 86_400))) fail('TOO_MANY', 'You already sent a request today. We will call you back.');
      const { data: t } = await client.models.SupportThread.create({ userId: sub, status: 'WAITING_HUMAN', subject: `Big deal · ${kind}`, participants: [sub], createdAt: now });
      if (!t) fail('REQUEST_FAILED', 'We could not send your request. Try again.');
      await client.models.SupportMessage.create({ threadId: t!.id, sender: 'USER', senderName: me!.firstName, participants: t!.participants, createdAt: now,
        text: `Call-back request for a big deal.\nType: ${kind}\nAmount: ₦${Math.round(amount).toLocaleString('en-NG')}${note ? `\nNote: ${note}` : ''}` });
      return out({ ok: true, threadId: t!.id });
    }
    // "Ask Cleer to call me" and "Someone can set it up for you": a support thread a person picks up and calls back on.
    case 'serviceHelpRequest': {
      const topic = p.topic === 'SET_UP' ? 'SET_UP' : 'CALL_ME';
      if (!(await withinRateLimit('serviceHelpRequest', sub, 3, 86_400))) fail('TOO_MANY', 'You already asked today. We will call you back.');
      const { data: t } = await client.models.SupportThread.create({ userId: sub, status: 'WAITING_HUMAN', subject: topic === 'SET_UP' ? 'Set-up help · call back' : 'Call-back request', participants: [sub], createdAt: now });
      if (!t) fail('REQUEST_FAILED', 'We could not send your request. Try again.');
      await client.models.SupportMessage.create({ threadId: t!.id, sender: 'USER', senderName: me!.firstName, participants: t!.participants, createdAt: now,
        text: topic === 'SET_UP' ? 'Please call me to help set up my prices and photos.' : 'Please call me back.' });
      return out({ ok: true, threadId: t!.id });
    }
    // "Ask for a review" on the Trust Score page: a person looks at the score's recent changes. Once a day.
    case 'trustReviewRequest': {
      const note = String(p.note ?? '').trim().slice(0, 500);
      if (!(await withinRateLimit('trustReviewRequest', sub, 1, 86_400))) fail('TOO_MANY', 'You already asked for a review today. A person will reply in your support chat.');
      const { data: rows } = await client.models.TrustEvent.listTrustEventsByUser({ userId: sub }, { sortDirection: 'DESC', limit: 5 });
      const recent = (rows ?? []).map(r => `${r.heading} (${(r.points ?? 0) > 0 ? '+' : ''}${r.points ?? 0})`).join('; ');
      const { data: t } = await client.models.SupportThread.create({ userId: sub, status: 'WAITING_HUMAN', subject: 'Trust score review', participants: [sub], createdAt: now });
      if (!t) fail('REQUEST_FAILED', 'We could not send your request. Try again.');
      await client.models.SupportMessage.create({ threadId: t!.id, sender: 'USER', senderName: me!.firstName, participants: t!.participants, createdAt: now,
        text: `Please review my trust score (now ${me!.trustScore ?? 'unknown'}).${recent ? `\nRecent changes: ${recent}` : ''}${note ? `\nWhy I think it is wrong: ${note}` : ''}` });
      return out({ ok: true, threadId: t!.id });
    }
    case 'supportEscalate': {
      const { data: t } = await client.models.SupportThread.get({ id: p.threadId });
      if (!t || t.userId !== sub || t.channel === 'WHATSAPP') fail('NOT_FOUND');
      await client.models.SupportThread.update({ id: t!.id, status: 'WAITING_HUMAN', archivedAt: null });
      await client.models.SupportMessage.create({ threadId: t!.id, sender: 'SYSTEM', text: 'Connecting you to a Cleer support agent…', participants: t!.participants, createdAt: now });
      return out({ ok: true });
    }
    default: {
      // v6: trusted person, bank check, banks, receipts, statements, privacy, data export
      const r = await v6Action(client, me, sub, event.arguments.action, p);
      if (r === undefined) fail('UNKNOWN_ACTION');
      return out(r);
    }
  }
};

