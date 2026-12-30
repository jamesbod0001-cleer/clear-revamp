import { readPublicNumbers } from '../shared/overview-rollup';
import { disputeOutcomes } from '../shared/dispute-outcomes';
import { listAll } from '../shared/list-all';
import { nearbySearch } from '../shared/nearby-search';
import { publicSeller, sellerMayAcceptOrders } from '../shared/public-seller';
import { publicQuestions } from '../shared/listing-questions';
import { startLinkOtp } from '../shared/link-otp';
import { sellerCardFigures } from '../shared/seller-card';
import { scamCheck, scamWeek } from '../shared/scam-shield';
import { hearSpeech, previewSpeech } from '../shared/speech';
import { AVA_VOICE, avaVoice, sayable } from '../shared/ava-voice';
import { avaTurn, splitSpokenSearch, spokenAnswer, VOICE_EXPECT } from '../shared/voice-search';
import { runEmailSignup, cleanupEmailSignup } from './email-signup-adapter';
import { callerIp } from '../shared/email-signup';
import { checkGuestCode, confirmGuestId, guestCheckoutOn, guestSession, startGuestCode } from '../shared/guest-session';
import { createGuestDeal, startGuestCheckout } from '../shared/guest-deal';
import { guestNotMe, guestTrack } from '../shared/guest-track';
import { guestCheckPayment } from '../shared/guest-payment-check';
import { refreshCollection } from '../shared/collection-refresh';
import { guestQuote } from '../shared/guest-quote';
import { getIdentityProvider } from '../shared/providers/identity-provider';
import { withinRateLimit } from '../shared/rate-limit';
import { retainerPeriod } from '../shared/retainer-period';
import { signupOtpCapabilities } from '../shared/otp-routing';
import { confirmFreshStart } from '../shared/number-recovery';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { pendingSignup } from '../shared/pending-signup';
import { paymentCapabilities } from '../shared/payment-capabilities';
import { riderPodLinkStatus } from '../shared/rider-pod';
import { doorRiderView } from '../shared/door-pay';
import { usersWithReferralCode } from '../shared/referral-code';
import { referrerView } from '../shared/referral-landing';
import { contactHolder } from '../shared/contact-claims';
import { createHash } from 'node:crypto';
import { recordTagView, shareTag } from '../shared/growth-hub';
import { reportShopPage, reportSuspiciousLink } from '../shared/chat-report';
import { sellerPayoutDestination } from '../shared/seller-checkout';
import { payoutNameVerdict } from '../shared/payout-name';
import { normalizePayCode, payCodeOpen, reportCounts, stateAfterReport, validPayCode } from '../shared/pay-code-guard';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { bringOpened } from '../shared/bring-buyers';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/public-lookup';
import type { Schema } from '../../data/resource';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const fail = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };

/**
 * publicLookup(kind, params) — API-key query for signed-out pages. Returns only non-sensitive fields.
 *  paymentLink {handle, slug} → link + seller preview (first name + last initial, verified, trust, completed)
 *  verifyLink  {url}          → GENUINE | EXPIRED | REVOKED | NOT_FOUND | NOT_CLEER (/a /p /s /pod /t /r links)
 *  referrer    {code}         → who an invite link is from (first name + last initial, trust, completed)
 * Protect with the WAF rate rule (see HANDOFF v3).
 */
/** What a buyer sees of a link: never the pickup address. A code being checked or paused shows as not open. */
async function publicLinkView(l: any) {
  if (!l) return null;
  await client.models.PaymentLink.update({ id: l.id, views: (l.views ?? 0) + 1 });
  const owner = await client.models.User.get({ id: l.ownerId });
  if (owner.errors?.length) fail('PROFILE_UNAVAILABLE', 'This seller profile could not be checked.');
  const seller = publicSeller(owner.data);
  return {
    id: l.id, title: l.title, slug: l.slug, handle: l.handle, amount: l.amount, monthlyRetainer: l.monthlyRetainer === true,
    // Only that courier delivery is offered: never the pickup address.
    deliveryEnabled: l.deliveryEnabled === true && l.amount != null,
    retainerMonth: l.monthlyRetainer === true ? retainerPeriod(new Date().toISOString()).month : null,
    active: l.active && sellerMayAcceptOrders(owner.data) && payCodeOpen(l.guardState), views: l.views, paidCount: l.paidCount,
    payCode: l.payCode ?? null, guardState: l.guardState ?? null,
    // The seller's live photo with Cleer's code, so the buyer can check who they are paying.
    proofPhoto: l.guardState === 'LIVE' ? l.proofPhoto ?? null : null, proofAt: l.guardState === 'LIVE' ? l.proofAt ?? null : null,
    photos: l.guardState === 'PAUSED' || l.guardState === 'REJECTED' ? [] : l.photos ?? [],
    seller: seller ? { ...seller, since: owner.data?.createdAt ? String(owner.data.createdAt).slice(0, 4) : null } : null,
  };
}

/**
 * Verify a link: who made it, as a payer already sees them (first name and last initial, never a full name or number),
 * and whether Cleer checked their ID.
 */
export function linkCreator(user: any): { creator?: string; creatorVerified?: boolean } {
  const seller = publicSeller(user);
  return seller?.name ? { creator: seller.name, creatorVerified: seller.verified } : {};
}

/** Where a genuine deal link's deal is, in a word: nothing about money or the people in it. */
export function dealStage(status: unknown): 'AWAITING_ACCEPTANCE' | 'AWAITING_PAYMENT' | 'UNDER_WAY' {
  if (status === 'AWAITING_RECIPIENT') return 'AWAITING_ACCEPTANCE';
  if (status === 'AWAITING_FUNDING') return 'AWAITING_PAYMENT';
  return 'UNDER_WAY';
}

/** How disputes ended, all time and this month (dispute-outcomes.ts). Counts and shares only. */
async function publicDisputeNumbers(monthStart?: string) {
  const rows = (await Promise.all((['OPEN', 'UNDER_REVIEW', 'RESOLVED', 'DISMISSED'] as const).map(status =>
    listAll<any>(nextToken => client.models.Dispute.listDisputeByStatus({ status }, { limit: 500, nextToken }))))).flat();
  // The month starts at Lagos midnight on the 1st.
  const since = monthStart ? new Date(`${monthStart}T00:00:00+01:00`).toISOString() : undefined;
  return { allTime: disputeOutcomes(rows), month: since ? disputeOutcomes(rows, since) : null };
}

let numbersCache: { at: number; value: unknown } | null = null;
let scamWeekCache: { at: number; value: unknown } | null = null;
export const handler = async (event: any): Promise<string | undefined> => {
  if (Array.isArray(event.Records)) { await cleanupEmailSignup(event.Records); return JSON.stringify({ ok: true }); }
  const emailMutation = typeof event.arguments?.action === 'string' && event.arguments?.kind === undefined;
  const raw = emailMutation ? event.arguments.input : event.arguments.params;
  const p = typeof raw === 'string' ? JSON.parse(raw) : (raw ?? {});
  const kind = emailMutation ? `emailSignup${String(event.arguments.action).slice(0, 1).toUpperCase()}${String(event.arguments.action).slice(1)}` : event.arguments.kind;
  switch (kind) {
    case 'emailSignupStart':
    case 'emailSignupConfirm':
    case 'emailSignupResend': {
      if (!emailMutation) fail('UNKNOWN_KIND', 'Use the email signup mutation.');
      const action = ({ emailSignupStart: 'start', emailSignupConfirm: 'confirm', emailSignupResend: 'resend' } as const)[kind as 'emailSignupStart'];
      const ip = callerIp(event.request?.headers?.['x-forwarded-for']);
      return JSON.stringify(await runEmailSignup(action, p, ip, async (email, phone) =>
        !!(await contactHolder(client, 'EMAIL', email)) || !!(await contactHolder(client, 'PHONE', phone))));
    }
    case 'freshStartConfirm':
      // The new holder of a recycled number confirms the code texted to it; the sign-in moves to their new account.
      return JSON.stringify(await confirmFreshStart(p, new CognitoIdentityProviderClient({}), process.env, { client }));
    case 'pendingSignup':
      // Is the sign-up this phone saved still waiting for its code? Cognito won't say (shared/pending-signup.ts).
      return JSON.stringify(await pendingSignup(p.username, new CognitoIdentityProviderClient({}), process.env.EMAIL_SIGNUP_POOL_ID));
    case 'appConfig':
      return JSON.stringify({ minAppBuild: Number(process.env.MIN_APP_BUILD ?? 0), paymentEnvironment: process.env.AMPLIFY_DATA_BUSINESS_ENV === 'prod' ? 'live' : 'sandbox', ...paymentCapabilities(), ...signupOtpCapabilities(), paymentsReady: process.env.AMPLIFY_DATA_BUSINESS_ENV !== 'prod' || process.env.FLW_PAYMENTS_READY === 'true',
        // PayBtn-5 "send the code to Cleer on WhatsApp": Cleer's chat number, only while the assistant answers there.
        whatsAppChat: /^[1-9]\d{9,14}$/.test(process.env.WHATSAPP_CHAT_NUMBER ?? '') ? process.env.WHATSAPP_CHAT_NUMBER : null });
    case 'cleerNumbers': {
      // Same totals the admin dashboard uses. Cached briefly because every signed-out visitor can ask.
      if (!numbersCache || numbersCache.at < Date.now() - 5 * 60_000) {
        const totals = await readPublicNumbers();
        numbersCache = { at: Date.now(), value: totals ? { ...totals, disputes: await publicDisputeNumbers((totals as any).month?.from) } : totals };
      }
      return JSON.stringify(numbersCache.value);
    }
    case 'scamWeek': {
      // Counts only (scam-shield.ts). Cached because every visitor to the free checker asks.
      if (!scamWeekCache || scamWeekCache.at < Date.now() - 15 * 60_000) scamWeekCache = { at: Date.now(), value: await scamWeek(client) };
      return JSON.stringify(scamWeekCache.value);
    }
    case 'nearbyStorefronts': {
      // Each search can cost a paid places lookup and many table reads, and signed-out visitors can call it.
      const who = event.identity?.sub ?? callerIp(event.request?.headers?.['x-forwarded-for']) ?? 'unknown';
      if (!(await withinRateLimit('nearbySearch', String(who), 120, 3600))) fail('TOO_MANY', 'Too many searches. Try again in a little while.');
      return JSON.stringify(await nearbySearch(client, p, false));
    }
    // storeView counts each open of a live shop page; badgeVisit only those that came from the seller's badge.
    case 'storeView':
    case 'badgeVisit': {
      const field = kind === 'storeView' ? 'views' : 'badgeVisits';
      const handle = typeof p.handle === 'string' ? p.handle.toLowerCase() : '';
      if (!/^[a-z0-9-]{3,24}$/.test(handle)) return JSON.stringify({ recorded: false });
      const result = await client.models.Storefront.storefrontByHandle({ handle });
      const store = result.data[0];
      if (result.errors?.length || result.data.length !== 1 || store?.status !== 'LIVE') {
        return JSON.stringify({ recorded: false });
      }
      // Growth hub: an open from a tagged share link (?src=ig-bio) is also counted for that tag. Never stops the count.
      const src = kind === 'storeView' ? shareTag(p.src) : null;
      if (src) await recordTagView(client, store as any, src).catch(() => false);
      let count = store[field];
      for (let attempt = 0; attempt < 3; attempt++) {
        const update = await client.graphql({
          query: 'mutation CountBadgeVisit($input: UpdateStorefrontInput!, $condition: ModelStorefrontConditionInput) { updateStorefront(input: $input, condition: $condition) { id } }',
          variables: {
            input: { id: store.id, [field]: (count ?? 0) + 1 },
            condition: { and: [{ status: { eq: 'LIVE' } }, count == null
              ? { or: [{ [field]: { attributeExists: false } }, { [field]: { attributeType: '_null' } }] }
              : { [field]: { eq: count } }] },
          },
        }) as any;
        if (update.data?.updateStorefront && !update.errors?.length) return JSON.stringify({ recorded: true });
        const current = await client.models.Storefront.get({ id: store.id });
        if (current.errors?.length || current.data?.status !== 'LIVE' || current.data[field] === count) break;
        count = current.data[field];
      }
      return JSON.stringify({ recorded: false });
    }
    // A customer opened a seller's shop from the seller's own WhatsApp message (Bring-4 results).
    case 'bringOpened':
      return JSON.stringify(await bringOpened(client, p.handle, p.token, new Date().toISOString()));
    case 'voiceSearch': {
      const { text, unsure } = await hearSpeech(p.audio, { ip: callerIp(event.request?.headers?.['x-forwarded-for']) ?? null });
      if (text.length >= 2 && (VOICE_EXPECT as readonly string[]).includes(p.expect)) return JSON.stringify(spokenAnswer(text, unsure, p.expect));
      return JSON.stringify(text.length < 2 ? { text: '', product: '', city: null, unsure: false } : { text, unsure, ...splitSpokenSearch(text) });
    }
    case 'voicePreview': return JSON.stringify({ text: await previewSpeech(p.audio, { ip: callerIp(event.request?.headers?.['x-forwarded-for']) ?? null }) });
    // Signed out, Ava uses the plain rule (no model): search now, asking only for the area when none is known.
    case 'avaTurn': {
      const typed = typeof p.text === 'string' ? p.text.replace(/\s+/g, ' ').trim().slice(0, 200) : '';
      const { text, unsure } = typed ? { text: typed, unsure: false } : await hearSpeech(p.audio, { ip: callerIp(event.request?.headers?.['x-forwarded-for']) ?? null });
      if (text.length < 2) return JSON.stringify({ text: '', unsure: false, product: '' });
      const turn = await avaTurn(null, text, p);
      return JSON.stringify({ text, unsure, ...turn, voice: turn.reply ? await avaVoice(turn.reply) : null });
    }
    case 'avaSay': {
      const line = sayable(p.text), who = callerIp(event.request?.headers?.['x-forwarded-for']) ?? 'unknown';
      if (!line || !(await withinRateLimit('avaSay', String(who), AVA_VOICE.sayPerIpHour, 3600))) return JSON.stringify({ voice: null });
      return JSON.stringify({ voice: await avaVoice(line) });
    }
    case 'avaQuestions': return JSON.stringify({ details: [] });
    // The free checker at /check, no sign-up.
    case 'scamCheck': return JSON.stringify(await scamCheck(client, { ip: callerIp(event.request?.headers?.['x-forwarded-for']) ?? null }, p.q));
    // Pay without an account (shared/guest-session.ts): off until GUEST_CHECKOUT_ENABLED is 'true'.
    case 'guestCodeStart': return JSON.stringify(await startGuestCode(p.phone, callerIp(event.request?.headers?.['x-forwarded-for']) ?? null, { client }));
    case 'guestCodeCheck': return JSON.stringify(await checkGuestCode(p.phone, p.code));
    // Paying needs a session whose BVN check passed (guest-session.ts guestSessionPhone).
    case 'guestCreateDeal':
    case 'guestQuote':
    case 'guestCheckout': {
      if (!guestCheckoutOn()) fail('NOT_AVAILABLE', 'Paying without an account isn’t open yet.');
      const s = guestSession(p.session);
      if (!s || s.tier !== 'BVN') fail('SESSION_ENDED', 'Your session has ended. Confirm your number again.');
      return JSON.stringify(kind === 'guestCreateDeal'
        ? await createGuestDeal(client, s!.phone, s!.firstName, p, { secret: process.env.HANDOVER_CODE_KEY ?? '' })
        : kind === 'guestQuote'
          ? await guestQuote(s!.phone, p.linkId, p.dropoff)
          : await startGuestCheckout(client, s!.phone, p));
    }
    // A guest's tracking page and "This wasn't me", opened with the key from their texts (guest-track.ts).
    case 'guestTrack':
      if (!(await withinRateLimit('guestTrackIp', callerIp(event.request?.headers?.['x-forwarded-for']) ?? 'unknown', 120, 3600))) fail('TOO_MANY', 'Too many tries. Try again in an hour.');
      return JSON.stringify(await guestTrack(client, p.shortCode, p.key, process.env.HANDOVER_CODE_KEY ?? ''));
    // Back from the card page, the guest's order page asks for the payment to be checked if the webhook hasn't marked
    // it (guest-payment-check.ts). A guest's card attempts are verified on Flutterwave v3 with this function's own key,
    // so no v4 sign-in is needed. 40 checks per order an hour is 10 minutes of the page asking every 15 seconds.
    case 'guestCheckPayment':
      if (!(await withinRateLimit('guestPayCheckIp', callerIp(event.request?.headers?.['x-forwarded-for']) ?? 'unknown', 600, 3600))) fail('TOO_MANY', 'Too many tries. Try again in an hour.');
      return JSON.stringify(await guestCheckPayment(client, p.shortCode, p.key, process.env.HANDOVER_CODE_KEY ?? '', {
        refresh: txId => refreshCollection(client, txId, '', env.AMPLIFY_DATA_BUSINESS_ENV!),
        allow: agreementId => withinRateLimit('guestPayCheck', agreementId, 40, 3600),
      }));
    case 'guestNotMe':
      if (!(await withinRateLimit('guestNotMeIp', callerIp(event.request?.headers?.['x-forwarded-for']) ?? 'unknown', 20, 3600))) fail('TOO_MANY', 'Too many tries. Try again in an hour.');
      return JSON.stringify(await guestNotMe(client, p.shortCode, p.key, process.env.HANDOVER_CODE_KEY ?? ''));
    // Pay on delivery by QR: the rider's page (shared/door-pay.ts). The page asks again every few seconds while waiting.
    case 'doorPayView':
      if (!(await withinRateLimit('doorPayViewIp', callerIp(event.request?.headers?.['x-forwarded-for']) ?? 'unknown', 900, 3600))) fail('TOO_MANY', 'Too many checks. Try again in a little while.');
      return JSON.stringify(await doorRiderView(client, p.shortCode, p.token, process.env.PUBLIC_WEB_BASE ?? ''));
    case 'guestIdCheck': return JSON.stringify(await confirmGuestId(p.session, p.bvn, { client, provider: await getIdentityProvider(), pepper: process.env.NIN_PEPPER ?? '' }));
    case 'linkOtpStart': return JSON.stringify(await startLinkOtp(client, p.shortCode, callerIp(event.request?.headers?.['x-forwarded-for']) ?? null));
    case 'listingQuestions': return JSON.stringify(await publicQuestions(client, p.listingId));
    // Referral-Landing: who an invite link is from. The lookup reads the user table, so each visitor gets a few an hour.
    case 'referrer': {
      const who = callerIp(event.request?.headers?.['x-forwarded-for']) ?? 'unknown';
      if (!(await withinRateLimit('referrerLookup', String(who), 30, 3600))) fail('TOO_MANY', 'Too many checks. Try again in a little while.');
      return JSON.stringify(await referrerView(client, p.code));
    }
    case 'sellerProfile': {
      const handle = typeof p.handle === 'string' ? p.handle.toLowerCase() : '';
      if (!/^[a-z0-9-]{3,24}$/.test(handle)) return JSON.stringify(null);
      const store = await client.models.Storefront.storefrontByHandle({ handle });
      if (store.errors?.length) fail('PROFILE_UNAVAILABLE', 'This seller profile could not be checked.');
      if (store.data.length !== 1) return JSON.stringify(null);
      const owner = await client.models.User.get({ id: store.data[0].ownerId });
      if (owner.errors?.length) fail('PROFILE_UNAVAILABLE', 'This seller profile could not be checked.');
      const profile = publicSeller(owner.data);
      // Reviews are ratings left after completed deals. Only stars, tags, a short comment and a first name are public.
      const rated = await client.models.Rating.ratingsByRatee({ rateeId: store.data[0].ownerId }, { sortDirection: 'DESC', limit: 200 });
      const ratings = (rated.data ?? []).filter(r => Number.isInteger(r.stars) && r.stars >= 1 && r.stars <= 5);
      const distribution = [5, 4, 3, 2, 1].map(stars => ratings.filter(r => r.stars === stars).length);
      const recent = await Promise.all(ratings.slice(0, 8).map(async r => {
        const rater = await client.models.User.get({ id: r.raterId });
        const who = publicSeller(rater.data)?.name || 'Cleer buyer';
        return { stars: r.stars, tags: (r.tags ?? []).filter(Boolean).slice(0, 4), comment: (r.comment ?? '').slice(0, 280), name: who, date: r.createdAt ? r.createdAt.slice(0, 10) : null };
      }));
      // Seller card figures read a year of deals, so only the seller card asks for them. A failure here must not take the page down.
      const card = p.card === true && profile?.active ? await sellerCardFigures(client, store.data[0].ownerId).catch(() => null) : null;
      // Trust-Public "Bank in her name": the account payouts go to carries the seller's verified name. Only yes or no is told.
      const bank = profile?.active ? await sellerPayoutDestination(client, store.data[0].ownerId).catch(() => null) : null;
      const bankInName = !!bank && payoutNameVerdict(owner.data, bank.bankResolvedName ?? bank.accountName ?? '', bank.userId === store.data[0].ownerId ? bank.nameAcceptedName : null).ok;
      return JSON.stringify({
        card, bankInName,
        profile, available: store.data[0].status === 'LIVE' && profile?.verified === true,
        memberSince: owner.data?.createdAt ? owner.data.createdAt.slice(0, 10) : null,
        lostDisputes: profile?.active ? owner.data?.lostDisputes ?? 0 : null,
        reviews: {
          count: ratings.length,
          average: ratings.length ? Math.round(ratings.reduce((t, r) => t + r.stars, 0) / ratings.length * 10) / 10 : null,
          distribution, recent,
        },
      });
    }
    case 'paymentLink': {
      const { data } = await client.models.PaymentLink.paymentLinkBySlug({ handle: String(p.handle ?? '').toLowerCase(), slug: { eq: String(p.slug ?? '') } });
      return JSON.stringify(await publicLinkView(data[0]));
    }
    // A buyer types a pay code from a video, picture or flyer (HEAD45) and gets the same page as the link.
    case 'payCode': {
      const who = event.identity?.sub ?? callerIp(event.request?.headers?.['x-forwarded-for']) ?? 'unknown';
      if (!(await withinRateLimit('payCodeLookup', String(who), 60, 3600))) fail('TOO_MANY', 'Too many tries. Try again in a little while.');
      const code = normalizePayCode(p.code);
      if (!validPayCode(code)) return JSON.stringify(null);
      const { data } = await client.models.PaymentLink.paymentLinkByPayCode({ payCode: code });
      return JSON.stringify(await publicLinkView(data?.[0]));
    }
    case 'shopReport': {
      const who = event.identity?.sub ?? callerIp(event.request?.headers?.['x-forwarded-for']) ?? 'unknown';
      if (!(await withinRateLimit('shopReport', String(who), 5, 24 * 3600))) fail('TOO_MANY', 'You have sent a few reports today. We’re looking at them.');
      return JSON.stringify(await reportShopPage(client, createHash('sha256').update(String(who)).digest('hex').slice(0, 16), p));
    }
    case 'linkReport': {
      const who = event.identity?.sub ?? callerIp(event.request?.headers?.['x-forwarded-for']) ?? 'unknown';
      if (!(await withinRateLimit('linkReport', String(who), 5, 24 * 3600))) fail('TOO_MANY', 'You have sent a few reports today. We’re looking at them.');
      return JSON.stringify(await reportSuspiciousLink(client, createHash('sha256').update(String(who)).digest('hex').slice(0, 16), p));
    }
    // "No, different name": a buyer reports the advert. Enough reports pause the code until a person has looked.
    case 'payCodeReport': {
      const who = event.identity?.sub ?? callerIp(event.request?.headers?.['x-forwarded-for']) ?? 'unknown';
      if (!(await withinRateLimit('payCodeReport', String(who), 5, 24 * 3600))) fail('TOO_MANY', 'You have sent a few reports today. We’re looking at them.');
      const { data: l } = await client.models.PaymentLink.get({ id: String(p.linkId ?? '') });
      if (!l) fail('NOT_FOUND', 'We could not find that code.');
      const sawName = String(p.sawName ?? '').trim().slice(0, 60);
      const old = typeof (l as any).reports === 'string' ? JSON.parse((l as any).reports) : ((l as any).reports ?? []);
      const reporterId = event.identity?.sub ?? null;
      const counts = reportCounts({ reporterId, ownerId: l!.ownerId,
        firstFromReporter: !!reporterId && await withinRateLimit('payCodeReportOnce', `${reporterId}:${l!.id}`, 1, 90 * 86_400) });
      const reportCount = Number((l as any).reportCount ?? 0) + (counts ? 1 : 0);
      const next = counts ? stateAfterReport((l as any).guardState, reportCount) : null;
      await client.models.PaymentLink.update({
        id: l!.id, reportCount, reports: JSON.stringify([{ sawName, at: new Date().toISOString(), signedIn: !!reporterId, counted: counts }, ...old].slice(0, 20)),
        ...(next ? { guardState: next, guardReasons: ['BUYER_REPORTS'], submittedAt: new Date().toISOString() } : {}),
      } as any);
      return JSON.stringify({ reported: true, paused: next === 'PAUSED' || (l as any).guardState === 'PAUSED' });
    }
    case 'verifyLink': {
      const rawLink = typeof p.url === 'string' ? p.url.trim() : '';
      const notCleer = () => JSON.stringify({ status: 'NOT_CLEER' });
      if (!rawLink || rawLink.length > 2048 || /[\\\x00-\x20\x7f]/.test(rawLink)) return notCleer();
      const host = new URL(process.env.PUBLIC_WEB_BASE!).host;
      let url: URL;
      try {
        url = new URL(/^[a-z][a-z0-9+.-]*:\/\//i.test(rawLink) ? rawLink : `https://${rawLink}`);
      } catch {
        return notCleer();
      }
      // Match the input too so URL's dot-segment and delimiter normalisation cannot bless a different path.
      const path = /^(?:https:\/\/)?[^/?#]+(\/[^?#]*)(?:[?#].*)?$/i.exec(rawLink)?.[1];
      if (url.protocol !== 'https:' || url.username || url.password ||
        (url.host !== host && url.host !== `www.${host}`) || path !== url.pathname) return notCleer();
      // A trusted-person or abroad-receiver link: /t/<token>. The token is a secret, so only its state is told, never
      // whose delivery it is.
      const trusted = /^\/t\/([A-Za-z0-9_-]{16,64})$/.exec(url.pathname);
      if (trusted) {
        const { data, errors } = await client.models.TrustedPerson.trustedPersonByToken({ tokenHash: createHash('sha256').update(trusted[1]).digest('hex') });
        if (errors?.length) fail('LINK_CHECK_UNAVAILABLE', 'We could not check the link right now.');
        const tp = data?.[0];
        if (!tp) return JSON.stringify({ status: 'NOT_FOUND' });
        if (tp.status === 'REVOKED') return JSON.stringify({ status: 'REVOKED' });
        if (tp.status === 'EXPIRED' || !(Date.parse(tp.linkExpiresAt) > Date.now())) return JSON.stringify({ status: 'EXPIRED' });
        const ag = await client.models.Agreement.get({ id: tp.agreementId });
        if (ag.errors?.length) fail('LINK_CHECK_UNAVAILABLE', 'We could not check the link right now.');
        if (!ag.data || ag.data.trustedPersonId !== tp.id) return JSON.stringify({ status: 'REVOKED' });
        return JSON.stringify({ status: 'GENUINE', createdAt: tp.createdAt });
      }
      // A friend's invite: /r/<referral code>. Finding a code reads many accounts, so it is limited per visitor.
      const referral = /^\/r\/([A-Za-z0-9]{4,32})$/.exec(url.pathname);
      if (referral) {
        const who = callerIp(event.request?.headers?.['x-forwarded-for']) ?? 'unknown';
        if (!(await withinRateLimit('verifyReferralLink', String(who), 30, 3600))) fail('TOO_MANY', 'Too many checks. Try again in a little while.');
        const owners = await usersWithReferralCode(client, referral[1].toUpperCase());
        if (!owners.length) return JSON.stringify({ status: 'NOT_FOUND' });
        const open = owners.some((u: any) => !['FROZEN', 'CLOSED'].includes(u.accountStatus ?? ''));
        return JSON.stringify({ status: open ? 'GENUINE' : 'REVOKED' });
      }
      // A rider's pay-at-the-door page: /door/<shortCode>/<token>. Only its state is told.
      const door = /^\/door\/([A-Za-z0-9-]{4,24})\/([A-Za-z0-9_-]{32})$/.exec(url.pathname);
      if (door) {
        const v = await doorRiderView(client, door[1], door[2], process.env.PUBLIC_WEB_BASE ?? '');
        return JSON.stringify({ status: v.state === 'WAITING' || v.state === 'PAID' ? 'GENUINE' : v.state === 'EXPIRED' ? 'EXPIRED' : v.state === 'CLOSED' ? 'REVOKED' : 'NOT_FOUND' });
      }
      const m = /^\/(a|p|s|pod)\/([a-z0-9-]+)(?:\/([a-z0-9-]+))?$/i.exec(url.pathname);
      if (!m || !['a', 'p', 's', 'pod'].includes(m[1]) || (m[1] === 'p') !== !!m[3]) return notCleer();
      const [, kind, rest, slug] = m;
      if (kind === 'a') {
        const { data, errors } = await client.models.Agreement.listAgreementByShortCode({ shortCode: rest.toUpperCase() });
        if (errors?.length) fail('LINK_CHECK_UNAVAILABLE', 'We could not check the link right now.');
        const ag = data[0];
        if (!ag || (ag.paymentLinkId && ag.acceptBy)) return JSON.stringify({ status: 'NOT_FOUND' });
        const { data: c } = await client.models.User.get({ id: ag.initiatorId });
        const status = ag.linkRevokedAt || ['DRAFT', 'CANCELLED', 'REJECTED', 'RELEASED'].includes(ag.status ?? '') ? 'REVOKED' : (ag.linkExpiresAt && ag.linkExpiresAt < new Date().toISOString()) ? 'EXPIRED' : 'GENUINE';
        return JSON.stringify({ status, creatorFirstName: c?.firstName, createdAt: ag.createdAt, lockedToMasked: ag.invitedPhone ? `${ag.invitedPhone.slice(0, 7)}•••${ag.invitedPhone.slice(-2)}` : null,
          ...linkCreator(c), ...(status === 'GENUINE' ? { stage: dealStage(ag.status) } : {}) });
      }
      if (kind === 'p') {
        const { data, errors } = await client.models.PaymentLink.paymentLinkBySlug({ handle: rest.toLowerCase(), slug: { eq: slug } });
        if (errors?.length) fail('LINK_CHECK_UNAVAILABLE', 'We could not check the link right now.');
        if (!data[0]) return JSON.stringify({ status: 'NOT_FOUND' });
        const owner = await client.models.User.get({ id: data[0].ownerId });
        if (owner.errors?.length) fail('LINK_CHECK_UNAVAILABLE', 'We could not check the link right now.');
        return JSON.stringify({ status: data[0].active && sellerMayAcceptOrders(owner.data) ? 'GENUINE' : 'REVOKED', createdAt: data[0].createdAt, ...linkCreator(owner.data) });
      }
      if (kind === 'pod') {
        const { data, errors } = await client.models.Agreement.listAgreementByShortCode({ shortCode: rest.toUpperCase() });
        if (errors?.length) fail('LINK_CHECK_UNAVAILABLE', 'We could not check the link right now.');
        const ag = data[0];
        if (!ag) return JSON.stringify({ status: 'NOT_FOUND' });
        const status = await riderPodLinkStatus(client, ag);
        return JSON.stringify({ status, createdAt: ag.createdAt });
      }
      const { data, errors } = await client.models.Storefront.storefrontByHandle({ handle: rest.toLowerCase() });
      if (errors?.length) fail('LINK_CHECK_UNAVAILABLE', 'We could not check the link right now.');
      if (!data[0]) return JSON.stringify({ status: 'NOT_FOUND' });
      const owner = await client.models.User.get({ id: data[0].ownerId });
      if (owner.errors?.length) fail('LINK_CHECK_UNAVAILABLE', 'We could not check the link right now.');
      return JSON.stringify({ status: data[0].status === 'LIVE' && publicSeller(owner.data)?.verified ? 'GENUINE' : 'REVOKED', creatorFirstName: data[0].name });
    }
    default: fail('UNKNOWN_KIND', 'Unknown lookup');
  }
};
