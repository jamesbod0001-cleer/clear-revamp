import { assertPaymentsAvailable } from '../shared/payment-readiness';
import { createHash, randomInt, randomUUID } from 'node:crypto';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/growth-action';
import type { Schema } from '../../data/resource';
import { caller, fail, isParticipant } from '../shared/auth.utils';
import { bindReferral, claimWithdrawal, settleWithdrawal } from '../shared/referral-money';
import { listAll } from '../shared/list-all';
import { getAccessToken, getBaseUrl } from '../shared/flutterwave.client';
import { nameMatchScore, NAME_MATCH_AUTO } from '../shared/name-match';
import { refreshTrust } from '../shared/trust';
import { createActivityRecord } from '../shared/activity.utils';
import { v6Action } from './v6-actions';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const ALPHA = 'abcdefghjkmnpqrstuvwxyz23456789';
const rand = (n: number, alpha = ALPHA) => Array.from({ length: n }, () => alpha[randomInt(0, alpha.length)]).join('');
const CODE = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const shortCode = () => { const c = rand(12, CODE); return `${c.slice(0, 4)}-${c.slice(4, 8)}-${c.slice(8)}`; };
const MIN_WITHDRAW = 1000;
const LOOKUPS_PER_HOUR = 30;
const lookups = new Map<string, { hour: number; count: number }>();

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
    // ---------------- v1: reminders + activity read state ----------------
    case 'setAgreementOptions': {
      const { data: ag } = await client.models.Agreement.get({ id: p.agreementId });
      if (!ag || ag.initiatorId !== sub) fail('NOT_FOUND');
      if (ag!.status !== 'DRAFT') fail('TOO_LATE', 'These can only be set when creating the agreement.');
      const feeBearer = ['SENDER', 'SPLIT', 'RECIPIENT'].includes(p.feeBearer) ? p.feeBearer : 'SENDER';
      const invitedPhone = typeof p.invitedPhone === 'string' && /^\+\d{10,15}$/.test(p.invitedPhone) ? p.invitedPhone : undefined;
      await client.models.Agreement.update({ id: ag!.id, isPerishable: p.isPerishable === true, feeBearer: feeBearer as any, ...(invitedPhone ? { invitedPhone, linkLocked: true } : {}), lastUpdatedBy: sub });
      // Tell an invitee who already has an account. Everyone else gets the link the creator shares.
      if (invitedPhone) {
        const { data: found } = await client.models.User.userByPhone({ phoneNumber: invitedPhone });
        if (found?.[0] && found[0].id !== sub) await createActivityRecord(client, found[0].id, 'AGREEMENT', 'New agreement', `${me!.firstName} sent you an agreement for “${ag!.description}”. Open ${process.env.PUBLIC_WEB_BASE}/a/${ag!.shortCode}`, ag!.id);
      }
      return out({ ok: true });
    }

    // Signed-in only, limited per user, and only a masked name: enough to confirm who you are paying.
    case 'lookupRecipient': {
      const digits = String(p.phone ?? '').replace(/\D/g, '');
      const national = digits.startsWith('234') ? digits.slice(3) : digits.replace(/^0/, '');
      if (national.length !== 10) fail('INVALID_PHONE', 'Enter a 10-digit Nigerian number.');
      const hour = Math.floor(Date.now() / 3_600_000);
      const used = lookups.get(sub);
      const count = used?.hour === hour ? used.count + 1 : 1;
      lookups.set(sub, { hour, count });
      if (count > LOOKUPS_PER_HOUR) fail('TOO_MANY', 'Too many lookups. Try again in an hour.');
      const { data } = await client.models.User.userByPhone({ phoneNumber: `+234${national}` });
      const u = data?.[0];
      if (!u) return out({ found: false });
      if (u.id === sub) fail('SELF', 'That’s your own number.');
      return out({ found: true, name: `${u.firstName} ${(u.lastName ?? '').slice(0, 1)}.`.trim(), trustScore: u.trustScore ?? null, completedCount: u.completedCount ?? 0 });
    }

    case 'sendReminder': {
      const { data: ag } = await client.models.Agreement.get({ id: p.agreementId });
      if (!ag || ag.initiatorId !== sub) fail('NOT_FOUND');
      if (!['AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(ag!.status!)) fail('NOT_PENDING', 'The other side already responded.');
      if (ag!.lastReminderAt && Date.now() - Date.parse(ag!.lastReminderAt) < 12 * 3_600_000) fail('TOO_SOON', 'You can send one reminder every 12 hours.');
      const otherId = ag!.participants?.find((x: any) => x !== sub);
      if (otherId) await createActivityRecord(client, otherId, 'AGREEMENT', 'Reminder', `${me!.firstName} is waiting for you on “${ag!.description}”.`, ag!.id);
      // SMS to the invited number when the other side hasn't joined yet (dispatch-activity-notification handles push for joined users).
      if (!otherId && ag!.invitedPhone) {
        const { getMessaging } = await import('../shared/providers/messaging-provider');
        await getMessaging().sendSms(ag!.invitedPhone, `Cleer: ${me!.firstName} sent you a payment agreement for "${ag!.description}". Open ${process.env.PUBLIC_WEB_BASE}/a/${ag!.shortCode}`).catch(() => null);
      }
      await client.models.Agreement.update({ id: ag!.id, lastReminderAt: now });
      return out({ ok: true, message: 'Reminder sent' });
    }
    case 'markActivitiesRead': {
      const { data } = await client.models.Activity.list({ filter: { userId: { eq: sub }, isRead: { eq: false } }, limit: 500 });
      await Promise.all(data.map(a => client.models.Activity.update({ id: a.id, isRead: true })));
      return out({ ok: true, count: data.length });
    }

    // ---------------- Onboarding (call once after sign-up) ----------------
    case 'onboard': {
      const { data: promos } = await client.models.Promo.promosByUser({ userId: sub });
      if (!promos.some(x => x.kind === 'FIRST_FREE')) await client.models.Promo.create({ id: `FIRST_FREE-${sub}`, userId: sub, kind: 'FIRST_FREE', label: 'Your first transaction is fee-free', maxAmount: 100_000, usesLeft: 1, expiresAt: new Date(Date.now() + 30 * 86_400_000).toISOString(), participants: [sub] });
      const code = String(p.referralCode ?? '').trim().toUpperCase();
      const boundCode = me.referredByCode || code;
      if (boundCode) {
        const referrers = await listAll((nextToken) => client.models.User.list({ filter: { referralCode: { eq: boundCode } }, nextToken }));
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
      let code = me.referralCode;
      if (!code) { code = `CLEER${createHash('sha256').update(sub).digest('hex').slice(0, 20).toUpperCase()}`; await client.models.User.update({ id: sub, referralCode: code }); }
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
      const { data: dests } = await client.models.PayoutDestination.list({ filter: { userId: { eq: sub } }, limit: 5 });
      const legal = `${me.legalFirstName ?? me.firstName} ${me.legalLastName ?? me.lastName}`;
      const dest = dests.find(d => nameMatchScore(legal, d.accountName) >= NAME_MATCH_AUTO);
      if (!dest) fail('NO_PAYOUT_ACCOUNT', 'Add a payout bank account in your own name first.');
      const reference = `REF-${randomUUID()}`;
      const w = { id: reference, userId: sub, amount, reference, status: 'PENDING', participants: [sub], createdAt: now };
      if (!(await claimWithdrawal(client, w))) fail('TRY_AGAIN', 'Please try again.');
      const businessEnv = env.AMPLIFY_DATA_BUSINESS_ENV!;
      try {
        const token = await getAccessToken({ clientId: businessEnv === 'prod' ? env.FLW_PROD_CLIENT_ID! : env.FLW_SANDBOX_CLIENT_ID!, clientSecret: businessEnv === 'prod' ? env.FLW_PROD_CLIENT_SECRET! : env.FLW_SANDBOX_CLIENT_SECRET!, businessEnv });
        const headers: Record<string, string> = { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', 'X-Idempotency-Key': reference };
        if (businessEnv !== 'prod') headers['X-Scenario-Key'] = 'scenario:successful';
        const res = await fetch(`${getBaseUrl(businessEnv)}/direct-transfers`, { method: 'POST', headers, body: JSON.stringify({ action: 'instant', type: 'bank', reference,
          payment_instruction: { source_currency: 'NGN', destination_currency: 'NGN', amount: { applies_to: 'destination_currency', value: amount }, recipient: { bank: { account_number: dest!.accountNumber, code: dest!.bankCode } } } }) });
        const body: any = await res.json().catch(() => ({}));
        if (!res.ok || body.status === 'failed') throw new Error(body?.error?.message ?? body?.message ?? `HTTP ${res.status}`);
        const updated = await client.models.ReferralWithdrawal.update({ id: w.id, flutterwaveId: body.data?.id });
        if (updated.errors?.length) throw new Error('Could not persist transfer reference');
        if (['SUCCESSFUL', 'SUCCEEDED', 'COMPLETED'].includes(String(body.data?.status).toUpperCase())) await settleWithdrawal(client, w, true);
      } catch (e: any) {
        // A timeout can mean the bank accepted the transfer. Hold it for reconciliation instead of enabling a second withdrawal.
        await client.models.ReferralWithdrawal.update({ id: w.id, failureReason: 'Provider confirmation pending; reconciliation required.' });
        return out({ ok: true, message: 'Your withdrawal is awaiting provider confirmation. It is recorded and will not be sent twice.' });
      }
      return out({ ok: true, message: `₦${amount.toLocaleString()} is on its way to ${dest!.bankName}.` });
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
      if (amount != null && !(amount >= 100)) fail('INVALID_AMOUNT', 'Minimum ₦100.');
      const handle = (me.referralCode ?? `${me.firstName}${rand(3, '23456789')}`).toLowerCase().replace(/[^a-z0-9]/g, '');
      const slug = `${title.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 24)}-${rand(4)}`;
      const { data } = await client.models.PaymentLink.create({ ownerId: sub, handle, slug, title, amount, category: p.category ?? 'physical_goods', active: true, views: 0, paidCount: 0, participants: [sub], createdAt: now });
      return out(data);
    }
    case 'setPaymentLinkActive': {
      const { data: l } = await client.models.PaymentLink.get({ id: p.id });
      if (!l || l.ownerId !== sub) fail('NOT_FOUND');
      const { data } = await client.models.PaymentLink.update({ id: l!.id, active: !!p.active });
      return out(data);
    }
    case 'createAgreementFromLink': {
      const { data: l } = await client.models.PaymentLink.get({ id: p.linkId });
      if (!l || !l.active) fail('UNAVAILABLE', 'This link is no longer active.');
      if (l!.ownerId === sub) fail('OWN_LINK', 'You can’t pay your own link.');
      const amount = l!.amount ?? Number(p.amount);
      if (!(amount >= 100)) fail('INVALID_AMOUNT', 'Minimum ₦100.');
      const { data: dests } = await client.models.PayoutDestination.list({ filter: { userId: { eq: l!.ownerId } }, limit: 1 });
      if (!dests.length) fail('SELLER_NO_PAYOUT', 'The seller hasn’t set up payouts yet.');
      const { data: ag } = await client.models.Agreement.create({
        shortCode: shortCode(), amount, currency: 'NGN', disbursementType: 'ONE_TIME', category: l!.category ?? 'physical_goods', description: l!.title,
        participants: [sub, l!.ownerId], initiatorId: sub, initiatorRole: 'SENDER', senderId: sub, recipientId: l!.ownerId,
        recipientAccountNumber: dests[0].accountNumber, recipientBankCode: dests[0].bankCode, status: 'AWAITING_FUNDING', paymentLinkId: l!.id, lastUpdatedBy: sub, createdAt: now,
      });
      return out(ag); // paidCount is incremented when FUNDED (see HANDOFF: flutterwave-webhook)
    }

    // ---------------- Promos / wallet ----------------
    case 'activePromo': {
      const { data } = await client.models.Promo.promosByUser({ userId: sub });
      const live = data.filter(x => (x.usesLeft ?? 0) > 0 && (!x.expiresAt || x.expiresAt > now)).sort((a, b) => (a.expiresAt ?? '9').localeCompare(b.expiresAt ?? '9'));
      return out(live[0] ?? null);
    }
    case 'walletWaitlist': {
      await client.models.WalletWaitlist.create({ id: sub, createdAt: now }).catch(() => null);
      return out({ ok: true, message: 'We’ll let you know when Cleer Wallet launches.' });
    }

    // ---------------- Ratings ----------------
    case 'submitRating': {
      const stars = Math.round(Number(p.stars));
      if (!(stars >= 1 && stars <= 5)) fail('INVALID_STARS');
      const { data: ag } = await client.models.Agreement.get({ id: p.agreementId });
      if (!ag || !isParticipant(ag, sub) || ag.status !== 'RELEASED') fail('NOT_ALLOWED', 'You can rate after the funds are released.');
      const rateeId = ag!.senderId === sub ? ag!.recipientId! : ag!.senderId!;
      const { data: existing } = await client.models.Rating.list({ filter: { agreementId: { eq: ag!.id }, raterId: { eq: sub } } });
      if (existing.length) fail('ALREADY_RATED');
      await client.models.Rating.create({ agreementId: ag!.id, raterId: sub, rateeId, stars, comment: p.comment ? String(p.comment).slice(0, 500) : undefined, participants: ag!.participants, createdAt: now });
      await refreshTrust(client, rateeId);
      return out({ ok: true });
    }

    // ---------------- Link security (v3) ----------------
    case 'linkStatus': {
      const { data: ag } = await client.models.Agreement.get({ id: p.agreementId });
      if (!ag || ag.initiatorId !== sub) fail('NOT_FOUND');
      const { data: ev } = await client.models.LinkEvent.linkEventsByAgreement({ agreementId: ag!.id }, { sortDirection: 'DESC', limit: 50 });
      const label: Record<string, string> = { OPENED: 'Link opened', BLOCKED_WRONG_NUMBER: 'Blocked: different phone number', ACCEPTED: 'Accepted', REVOKED: 'Revoked / regenerated', EXPIRED_ATTEMPT: 'Opened after expiry', REPORTED: 'Reported as suspicious' };
      return out({ lockedToMasked: ag!.invitedPhone ? `${ag!.invitedPhone.slice(0, 7)}•••${ag!.invitedPhone.slice(-2)}` : 'Not locked', isRevoked: !!ag!.linkRevokedAt,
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
      const { data: all } = await client.models.SupportThread.list({ filter: { userId: { eq: sub } }, limit: 50 });
      let t = all.filter(x => x.status !== 'RESOLVED').sort((a, b) => (b.createdAt ?? '').localeCompare(a.createdAt ?? ''))[0];
      if (!t) t = (await client.models.SupportThread.create({ userId: sub, status: 'AI', subject: p.subject ?? 'Help', agreementId: p.agreementId, participants: [sub], createdAt: now })).data!;
      const { data: msgs } = await client.models.SupportMessage.supportMessagesByThread({ threadId: t.id }, { sortDirection: 'ASC', limit: 200 });
      return out({ thread: t, messages: msgs });
    }
    case 'supportSend': {
      const { data: t } = await client.models.SupportThread.get({ id: p.threadId });
      if (!t || t.userId !== sub) fail('NOT_FOUND');
      if (!String(p.text ?? '').trim() && !p.attachmentKey) fail('EMPTY');
      const { data } = await client.models.SupportMessage.create({ threadId: t!.id, sender: 'USER', senderName: me!.firstName, text: String(p.text ?? '').slice(0, 2000) || '[attachment]', attachmentKey: p.attachmentKey, participants: t!.participants, createdAt: now });
      if (t!.status === 'RESOLVED') await client.models.SupportThread.update({ id: t!.id, status: 'WAITING_HUMAN' });
      return out(data);
    }
    case 'supportEscalate': {
      const { data: t } = await client.models.SupportThread.get({ id: p.threadId });
      if (!t || t.userId !== sub) fail('NOT_FOUND');
      await client.models.SupportThread.update({ id: t!.id, status: 'WAITING_HUMAN' });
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

