import { retainerAlertTarget } from '../shared/retainer-reminders';
import { completionFollowupId } from '../shared/completed-deal-followup';
import { restockStorefrontHandle } from '../shared/restock-watch';
import { STAFF_INVITE_TARGET } from '../shared/store-staff';
import { LOCK_ALERT_TARGET, SIGN_IN_ALERT_TARGET } from '../shared/takeover-lock';
import { businessBooks, saveBusinessExpense } from '../shared/business-books';
import { serviceDay, serviceMoney } from '../shared/service-desk';
import { createHash, randomBytes, randomInt } from 'node:crypto';
import { createActivityRecord } from '../shared/activity.utils';
import { publicName } from '../shared/public-name';
import { fail, isParticipant } from '../shared/auth.utils';
import { withinRateLimit } from '../shared/rate-limit';
import { RULES, gatewayFeeFor, itemAmountOf, deliveryFeeOf, payoutSendCost } from '../shared/rules';
import { feeShares } from '../shared/level-perks';
import { nigerianBanks } from '../shared/banks';
import { buildStatement } from '../shared/statement';
import { cancelAction, successfulCharge } from '../shared/cancel';
import { closeNoShow, noShowState } from '../shared/deposit-no-show';
import { answerPriceProposal, linkTarget, proposePrice } from '../shared/price-proposal';
import { listAll } from '../shared/list-all';
import { eventPreferences, notificationPreferences, notificationAvailability, pushDetailsHidden, reminderPreferences, withPreference, type EventPreference, type ReminderPreference } from '../shared/notification-preferences';
import { policiesEmail } from '../shared/policies-email';
import { whatsAppLinkAction } from '../shared/wa-bot/link-actions';

/**
 * v6 growthAction actions. Wire from growth-action/handler.ts `default:` branch:
 *   default: { const r = await v6Action(client, me, sub, event.arguments.action, p); if (r === undefined) fail('UNKNOWN_ACTION'); return out(r); }
 *
 *  trustedCreate · trustedUpdate · trustedRevoke · trustedForAgreement      (F6)
 *  bankCheckStart · bankCheckStatus · banks                                 (F4, F5)
 *  receipt · statement · statementEmailGet/Set · statementEmailSendNow       (F7)
 *  acceptAsSeller · cancelOptions · cancelNow · cancelRequest · cancelRespond · cancelWithdraw · cancelNoDelivery · refundStatus (v7)
 *  privacyGet · privacySet · dataExport                                     (F8)
 */
export async function v6Action(client: any, me: any, sub: string, action: string, p: any): Promise<unknown> {
  const now = new Date();
  // v7 · cancellation & refunds (shared/cancel.ts)
  if (['acceptBuyerInvitation', 'namedPayout', 'declineInvitation', 'acceptAsSeller', 'cancelOptions', 'cancelNow', 'cancelRequest', 'cancelRespond', 'cancelWithdraw', 'cancelNoDelivery', 'refundStatus'].includes(action)) return cancelAction(client, sub, action, p);
  // Dep-7: the seller's view of a deposit order the customer hasn't collected, and closing it after the hold time.
  if (action === 'depositNoShow' || action === 'closeNoShow') {
    const { data: a } = await client.models.Agreement.get({ id: String(p.agreementId ?? '') });
    if (!a || a.recipientId !== sub) fail('NOT_FOUND');
    if (action === 'closeNoShow') return closeNoShow(client, a, sub);
    const s = await noShowState(client, a);
    if (!s) fail('NOT_A_DEPOSIT_ORDER', 'This isn’t a deposit order.');
    return s;
  }
  if (action === 'proposePrice') return proposePrice(client, sub, p);
  if (action === 'answerPriceProposal') return answerPriceProposal(client, sub, p);
  switch (action) {
    case 'activityDetails': {
      const r = await client.models.Activity.get({ id: p.id });
      if (r.errors?.length) fail('LOOKUP_FAILED');
      const activity = r.data;
      if (!activity || activity.userId !== sub) fail('NOT_FOUND');
      if (!activity.isRead) {
        const update = await client.models.Activity.update({ id: activity.id, isRead: true });
        if (update.errors?.length) fail('UPDATE_FAILED');
      }
      const retainer = retainerAlertTarget(activity.entityId);
      if (retainer) return { activity: { ...activity, isRead: true }, retainer };
      const storefrontHandle = restockStorefrontHandle(activity.entityId);
      if (storefrontHandle) return { activity: { ...activity, isRead: true }, storefrontHandle };
      // A shop team invite is answered in Business tools.
      if (activity.entityId === STAFF_INVITE_TARGET) return { activity: { ...activity, isRead: true }, agreementId: null, businessTools: true };
      // Alerts-Map: "We locked your account to keep it safe" opens the lock pages.
      if (activity.entityId === LOCK_ALERT_TARGET) return { activity: { ...activity, isRead: true }, agreementId: null, accountLock: true };
      if (activity.entityId === SIGN_IN_ALERT_TARGET) return { activity: { ...activity, isRead: true }, agreementId: null, accountDevices: true };
      // A seller not yet on a deal: the notice opens the link they were sent.
      const shortCode = linkTarget(activity.entityId);
      if (shortCode) return { activity: { ...activity, isRead: true }, agreementId: null, linkShortCode: shortCode };
      // Find a product: the buyer's requests; a seller's "buyers looking near you"; a new seller's first steps.
      if (activity.entityId === 'find:requests') return { activity: { ...activity, isRead: true }, agreementId: null, findRequests: true };
      if (typeof activity.entityId === 'string' && activity.entityId.startsWith('wanted:')) return { activity: { ...activity, isRead: true }, agreementId: null, wantedNearYou: true };
      if (activity.entityId === 'sell:start') return { activity: { ...activity, isRead: true }, agreementId: null, sellerStart: true };
      // "Your trust score went down": open the score history, where the user can ask for a review.
      if (activity.entityId === 'trust:score') return { activity: { ...activity, isRead: true }, agreementId: null, trustScore: true };
      let agreementId: string | null = null;
      let deal: Record<string, unknown> | null = null;
      if (activity.entityId) {
        const a = await client.models.Agreement.get({ id: activity.entityId });
        if (a.errors?.length) fail('LOOKUP_FAILED');
        if (a.data && isParticipant(a.data, sub)) {
          agreementId = a.data.id;
          // Activity-Detail: the deal behind the alert. The other side is shown as first name and last initial only.
          const otherId = a.data.senderId === sub ? a.data.recipientId : a.data.senderId;
          const other = otherId ? (await client.models.User.get({ id: otherId }).catch(() => ({ data: null }))).data : null;
          deal = {
            shortCode: a.data.shortCode, title: a.data.description, amount: a.data.amount, status: a.data.status,
            counterparty: publicName(other), checksUntil: a.data.status === 'READY_FOR_RELEASE' ? a.data.releaseEligibleAt ?? null : null,
          };
          if (a.data.senderId === sub && activity.id === completionFollowupId(a.data.id, sub)) {
            const seller = await client.models.User.get({ id: a.data.recipientId });
            if (seller.errors?.length) fail('LOOKUP_FAILED');
            const name = [seller.data?.legalFirstName ?? seller.data?.firstName,
              seller.data?.legalLastName ?? seller.data?.lastName].filter(Boolean).join(' ');
            return { activity: { ...activity, isRead: true }, agreementId, deal, completionFollowup: true,
              counterpartyName: name === 'Pending Verification' ? null : name || null };
          }
        }
      }
      return { activity: { ...activity, isRead: true }, agreementId, deal };
    }
    case 'registerDevice': {
      if (!/^[a-f0-9]{64}$/.test(p.installationId ?? '')) fail('INVALID_DEVICE');
      const result = await client.models.User.update({ id: sub, deviceInstallationHash: sha(`device:${p.installationId}`) });
      if (result.errors?.length) fail('DEVICE_REGISTRATION_FAILED');
      return { ok: true };
    }
    case 'notificationGet': return { preferences: notificationPreferences(me.notificationPreferences), available: notificationAvailability(), shopReminders: me.shopRemindersOff !== true,
      reminders: reminderPreferences(me.notificationPreferences), hideDetails: pushDetailsHidden(me.notificationPreferences),
      events: { ...eventPreferences(me.notificationPreferences), offers: me.privacyOffers === true } };
    case 'notificationEventSet': {
      // Profile → Notifications per event. Money, disputes and account safety have no switch: they always go.
      if (!['delivery', 'chat', 'offers'].includes(p.key) || typeof p.enabled !== 'boolean') fail('INVALID_PREFERENCE');
      if (p.key === 'offers') {
        // The same switch as Data & privacy → "Offers & referral news".
        const r = await client.models.User.update({ id: sub, privacyOffers: p.enabled });
        if (r.errors?.length) fail('UPDATE_FAILED');
      } else {
        const events = { ...eventPreferences(me.notificationPreferences), [p.key as EventPreference]: p.enabled };
        await savePreferences(client, me, sub, withPreference(me.notificationPreferences, { events }));
      }
      return { events: { ...eventPreferences(me.notificationPreferences), offers: me.privacyOffers === true, [p.key]: p.enabled } };
    }
    case 'policiesEmail':
      return policiesEmail(me, sub, p);
    case 'shopRemindersSet': {
      if (typeof p.enabled !== 'boolean') fail('INVALID_PREFERENCE');
      const r = await client.models.User.update({ id: sub, shopRemindersOff: !p.enabled });
      if (r.errors?.length) fail('UPDATE_FAILED');
      return { shopReminders: p.enabled };
    }
    case 'notificationSet': {
      const channels = ['push', 'email', 'sms'];
      if (!channels.includes(p.channel) || typeof p.enabled !== 'boolean') fail('INVALID_PREFERENCE');
      if (p.enabled && !notificationAvailability()[p.channel as 'push' | 'email' | 'sms']) fail('CHANNEL_UNAVAILABLE', 'This notification channel is not available yet.');
      if (p.enabled && p.channel === 'email' && (!me.email || !me.isEmailVerified)) fail('VERIFY_EMAIL', 'Verify your email before enabling email updates.');
      const preferences = { ...notificationPreferences(me.notificationPreferences), [p.channel]: p.enabled };
      // The reminder switches and the privacy switch live in the same JSON: a channel change carries them along.
      await savePreferences(client, me, sub, withPreference(me.notificationPreferences, preferences));
      return { preferences, available: notificationAvailability() };
    }
    case 'reminderSet': {
      if (!['suggestions', 'quietHours'].includes(p.key) || typeof p.enabled !== 'boolean') fail('INVALID_PREFERENCE');
      const reminders = { ...reminderPreferences(me.notificationPreferences), [p.key as ReminderPreference]: p.enabled };
      await savePreferences(client, me, sub, { ...withPreference(me.notificationPreferences, {}), ...reminders });
      return { reminders };
    }
    case 'notificationPrivacySet': {
      // "Hide notification details": pushes then say only that there is an update (shared/notification-preferences.ts).
      if (typeof p.hidden !== 'boolean') fail('INVALID_PREFERENCE');
      await savePreferences(client, me, sub, withPreference(me.notificationPreferences, { hideDetails: p.hidden }));
      return { hideDetails: p.hidden };
    }
    case 'recipientTrust': {
      if (!/^\d{10}$/.test(p.accountNumber ?? '') || !/^[A-Za-z0-9_-]{2,12}$/.test(p.bankCode ?? '')) fail('INVALID_ACCOUNT');
      // Says whether an account belongs to a Cleer user, so it is capped to stop account numbers being walked.
      if (!(await withinRateLimit('recipientTrust', sub, 30, 3600))) fail('TOO_MANY', 'Too many checks. Try again in an hour.');
      const destination = await client.models.PayoutDestination.get({ accountNumber: p.accountNumber, bankCode: p.bankCode });
      if (destination.errors?.length) fail('LOOKUP_FAILED');
      if (!destination.data?.userId) return { registered: false, trustScore: null, joinedAt: null };
      if (destination.data.userId === sub) fail('SELF_TRANSFER', 'You can’t send money to yourself.');
      const user = await client.models.User.get({ id: destination.data.userId });
      if (user.errors?.length) fail('LOOKUP_FAILED');
      const score = user.data?.trustScore;
      return { registered: !!user.data, trustScore: Number.isInteger(score) && score >= 0 && score <= 100 ? score : null, joinedAt: user.data?.createdAt ?? null };
    }
    // ---------------- F6 trusted person ----------------
    case 'trustedCreate':
    case 'trustedUpdate': {
      const ag = await ownedAgreement(client, sub, p.agreementId);
      if (ag.senderId !== sub) fail('FORBIDDEN', 'Only the buyer can add a trusted person.');
      if (!['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(ag.status)) fail('NOT_ALLOWED', 'You can add a trusted person while the delivery is pending.');
      const name = String(p.name ?? '').trim();
      const phone = toNgE164(p.phone);
      if (name.length < 2) fail('INVALID_NAME', 'Add their full name.');
      if (!phone) fail('INVALID_PHONE', 'Add their 10-digit Nigerian number.');
      const rel = ['PARENT', 'SIBLING', 'SPOUSE', 'FRIEND', 'OTHER'].includes(p.relationship) ? p.relationship : 'OTHER';
      const token = randomBytes(18).toString('base64url');
      // Only goods have a handover to witness; on other agreements the link never releases money.
      const goods = ag.category === 'physical_goods' || ag.category === 'PHYSICAL_GOODS' || !!ag.activeShipmentId;
      const fields = {
        name, phoneE164: phone, relationship: rel, canReport: p.canReport !== false, canRelease: goods && !!p.canRelease,
        tokenHash: sha(token), linkExpiresAt: new Date(now.getTime() + 21 * 86_400_000).toISOString(), status: 'INVITED' as const,
        checks: [], codeRevealedAt: null, reportReason: null, reportPhotoKeys: [], actedAt: null,
      };
      const { data: existing } = await client.models.TrustedPerson.trustedPeopleByAgreement({ agreementId: ag.id });
      for (const t of existing.filter((t: any) => t.status !== 'REVOKED')) await client.models.TrustedPerson.update({ id: t.id, status: 'REVOKED' });
      const { data: tp } = await client.models.TrustedPerson.create({ ownerId: sub, agreementId: ag.id, participants: [sub], ...fields });
      await client.models.Agreement.update({ id: ag.id, trustedPersonId: tp.id, lastUpdatedBy: sub });
      const link = `${process.env.PUBLIC_WEB_BASE ?? 'https://cleerpayments.com'}/t/${token}`;
      const { getMessaging } = await import('../shared/providers/messaging-provider');
      await getMessaging().sendSms(phone, goods
        ? `Cleer: ${me.firstName} asked you to receive and check a delivery for them. Open ${link} . Only give the rider the code after you have checked the item.`
        : `Cleer: ${me.firstName} asked you to check a job on site for them and confirm or report each stage. Open ${link}`);
      return { trustedPerson: publicTp(tp) };
    }
    case 'trustedRevoke': {
      const tp = await ownTp(client, sub, p.trustedPersonId);
      await client.models.TrustedPerson.update({ id: tp.id, status: 'REVOKED' });
      await client.models.Agreement.update({ id: tp.agreementId, trustedPersonId: null, lastUpdatedBy: sub });
      return { ok: true };
    }
    case 'trustedForAgreement': {
      const ag = await ownedAgreement(client, sub, p.agreementId);
      if (!ag.trustedPersonId) return { trustedPerson: null };
      const { data: tp } = await client.models.TrustedPerson.get({ id: ag.trustedPersonId });
      return { trustedPerson: tp && tp.ownerId === sub && tp.status !== 'REVOKED' ? publicTp(tp) : null };
    }

    // ---------------- F4 / F5 bank check + bank list ----------------
    case 'banks': return { banks: await nigerianBanks() };
    case 'bankCheckStart': {
      if (!me.nameLocked) fail('ID_FIRST', 'Verify your NIN or BVN first.');
      const reference = `CLR-${Array.from({ length: 4 }, () => 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'[randomInt(0, 32)]).join('')}`;
      const { data: bc } = await client.models.BankCheck.create({
        userId: sub, participants: [sub], reference, bankCode: p.bankCode ?? null, bankName: p.bankName ?? null,
        status: 'PENDING', expiresAt: new Date(now.getTime() + 48 * 3_600_000).toISOString(),
      });
      return {
        id: bc.id, reference, amount: RULES.diaspora.bankCheckAmount,
        account: { number: process.env.BANK_CHECK_ACCOUNT_NUMBER ?? '', bank: process.env.BANK_CHECK_BANK_NAME ?? '', name: process.env.BANK_CHECK_ACCOUNT_NAME || 'Cleer Verify' },
      };
    }
    case 'bankCheckStatus': {
      const { data: bc } = await client.models.BankCheck.get({ id: p.id });
      if (!bc || bc.userId !== sub) fail('NOT_FOUND');
      if (bc.status === 'PENDING' && Date.parse(bc.expiresAt) < now.getTime()) {
        await client.models.BankCheck.update({ id: bc.id, status: 'EXPIRED' }); return { status: 'EXPIRED' };
      }
      // A name that matched but was still refused means the bank account belongs to another Cleer account.
      const outcome = (bc as any).outcome as string | null | undefined;
      const inUse = outcome === 'ACCOUNT_IN_USE' || (!outcome && bc.status === 'MISMATCH' && (bc.nameScore ?? 0) >= RULES.payouts.nameMatchMin);
      // Money that came in for the check and what went back (less the bank charge), for the wrong-amount answer.
      const received = Number((bc as any).receivedAmount ?? 0);
      const returned = received > 0 ? Math.max(0, Math.round((received - payoutSendCost(received)) * 100) / 100) : null;
      // A wrong amount leaves the check open; the page says so instead of "still waiting".
      const status = bc.status === 'PENDING' && outcome === 'WRONG_AMOUNT' ? 'WRONG_AMOUNT' : bc.status;
      return { status, outcome: outcome ?? null, senderAccountName: bc.senderAccountName, last4: bc.senderAccountLast4, bankName: bc.bankName,
        ...(inUse ? { reason: 'ACCOUNT_IN_USE' } : {}), ...(received > 0 ? { receivedAmount: received, returned } : {}),
        ...(bc.status === 'REVIEW' ? { proofSent: !!(bc as any).proofKey } : {}) };
    }
    // A new surname at the bank (marriage, deed poll): the person uploads proof for a person at Cleer to review.
    case 'bankCheckProof': {
      const { data: bc } = await client.models.BankCheck.get({ id: p.id });
      if (!bc || bc.userId !== sub) fail('NOT_FOUND');
      if (bc.status !== 'REVIEW' || (bc as any).outcome !== 'SURNAME_CHANGED') fail('NOT_NEEDED', 'This bank check doesn’t need proof.');
      if ((bc as any).proofKey) return { status: 'REVIEW', proofSent: true };
      const key = String(p.key ?? '');
      const prefix = `kyc/${me.identityId}/`;
      if (!me.identityId || !key.startsWith(prefix) || key.length <= prefix.length || key.length > 1024 || /[\\\x00-\x1f]/.test(key) || key.split('/').some(x => x === '..' || x === '.')) fail('INVALID_MEDIA_KEY', 'Use a file uploaded from your own account.');
      await client.models.BankCheck.update({ id: bc.id, proofKey: key } as any);
      const caseId = `BANK-NAME-${bc.id}`;
      if (!(await client.models.ExceptionCase.get({ id: caseId })).data) {
        await client.models.ExceptionCase.create({ id: caseId, kind: 'NAME_MISMATCH', severity: 'MEDIUM', status: 'OPEN', userId: sub,
          summary: `Bank check: new surname. Verified name ${[me.legalFirstName, me.legalLastName].filter(Boolean).join(' ')}; the bank says ${bc.senderAccountName ?? 'another name'} (${bc.bankName ?? 'bank'} ••${bc.senderAccountLast4 ?? ''}). Proof uploaded.`,
          suggestedAction: 'Open the proof. If the marriage certificate or deed poll links the two surnames, accept the new surname: the account becomes their payout bank. Otherwise refuse it.',
          createdAt: now.toISOString() });
      }
      await createActivityRecord(client, sub, 'PAYMENT', 'Proof received', 'A person at Cleer will review your proof of name change within 24 hours. We’ll tell you here when it’s done.');
      return { status: 'REVIEW', proofSent: true };
    }

    // ---------------- F7 receipts + statements ----------------
    case 'receipt': {
      const ag = await ownedAgreement(client, sub, p.agreementId);
      if (!['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED', 'DISPUTED', 'CANCELLED', 'REJECTED'].includes(ag.status)) fail('NO_RECEIPT', 'A receipt is available once the agreement is funded.');
      const charge = await successfulCharge(client, ag.id);
      // A deal that ended before anyone paid has nothing to show a receipt for.
      if (['CANCELLED', 'REJECTED'].includes(ag.status) && !charge && !ag.fundedAt) fail('NO_RECEIPT', 'No money was paid on this deal, so there’s no receipt.');
      const out = ag.senderId === sub;
      // The same figures the buyer was charged and the seller is paid from (to the kobo, on item plus delivery).
      const fee = gatewayFeeFor(ag.amount), shares = feeShares(ag.amount, ag.feeBearer, ag.feeWaived);
      // Once the deal has ended the seller's total is what was really paid out to them: nothing on a cancelled deal,
      // and their own share when the payout was split or a fee was recovered. Until then it is the expected figure.
      let sellerTotal = itemAmountOf(ag as any) - shares.seller;
      if (!out && ['RELEASED', 'CANCELLED', 'REJECTED'].includes(ag.status)) {
        const mine = (await listAll<any>(nextToken => client.models.Payout.list({ filter: { agreementId: { eq: ag.id } }, nextToken })))
          .filter((x: any) => x.agreementId === ag.id && (x.payeeId ?? ag.recipientId) === sub && x.status !== 'FAILED');
        const paid = mine.filter((x: any) => x.status === 'SUCCESSFUL').reduce((n: number, x: any) => n + (x.amount ?? 0), 0);
        if (ag.status !== 'RELEASED') sellerTotal = paid;
        else if (mine.length && mine.every((x: any) => x.status === 'SUCCESSFUL')) sellerTotal = paid;
      }
      return {
        code: ag.shortCode, item: ag.description, amount: ag.amount, direction: out ? 'OUT' : 'IN', status: ag.status,
        fundedAt: ag.fundedAt ?? charge?.createdAt ?? ag.createdAt, paidWith: PAID_WITH[charge?.paymentMethodType ?? ''] ?? null,
        gatewayFee: ag.feeWaived ? 0 : fee, feeBearer: ag.feeWaived ? 'WAIVED' : (ag.feeBearer ?? 'SENDER'), cleerFee: 0,
        itemAmount: itemAmountOf(ag as any), deliveryFee: deliveryFeeOf(ag as any) || null,
        total: Math.round((out ? ag.amount + shares.buyer : sellerTotal) * 100) / 100,
        deliveryMethod: ag.deliveryMethod ?? null, milestones: ag.disbursementType === 'MILESTONES',
        // v7 — refund lines for cancelled agreements
        cancelReason: ag.cancelReason ?? null,
        refunds: ['CANCELLED', 'REJECTED'].includes(ag.status) ? (await listAll<any>(nextToken => client.models.Refund.list({ filter: { agreementId: { eq: ag.id } }, nextToken }))).filter((r: any) => r.agreementId === ag.id).map((r: any) => ({ amount: r.amount, status: r.status, feeKept: r.feeKept ?? 0, feeRefunded: !!r.feeRefunded, createdAt: r.createdAt })) : [],
      };
    }
    case 'statement': {
      if (!/^\d{4}-\d{2}$/.test(String(p.month ?? ''))) fail('INVALID_MONTH', 'Use YYYY-MM.');
      try { return await buildStatement(client, sub, String(p.month)); } // shared with the monthly email job
      catch (e) { console.error('statement failed', e); fail('STATEMENT_UNAVAILABLE', 'We could not load this statement. Try again.'); }
    }
    case 'businessBooks':
      return businessBooks(client, sub, p.month);
    // A service seller's bookings and orders in a window, and their money this week (shared/service-desk.ts).
    case 'serviceDay':
      return serviceDay(client, sub, p ?? {});
    case 'serviceMoney':
      return serviceMoney(client, sub);
    case 'saveBusinessExpense':
      return saveBusinessExpense(client, sub, p, now);
    case 'removeBusinessExpense': {
      const result = await client.models.BusinessExpense.get({ id: String(p.id ?? '') });
      if (result.errors?.length) fail('EXPENSE_UNAVAILABLE', 'We could not check this expense. Try again.');
      if (!result.data) return { ok: true };
      if (result.data.ownerId !== sub) fail('NOT_FOUND');
      const removed = await client.models.BusinessExpense.delete({ id: result.data.id });
      if (removed.errors?.length) fail('EXPENSE_UNAVAILABLE', 'We could not remove this expense. Try again.');
      return { ok: true };
    }
    case 'statementEmailGet':
      return { enabled: me.statementEmail ?? true, email: me.email ?? null, verified: !!me.isEmailVerified };
    case 'statementEmailSet':
      await client.models.User.update({ id: sub, statementEmail: !!p.enabled });
      return { enabled: !!p.enabled };
    case 'statementEmailSendNow': {
      if (!me.email) fail('NO_EMAIL', 'Add an email in Profile first.');
      // An address nobody has proved they own must not receive money records.
      if (me.isEmailVerified !== true) fail('EMAIL_NOT_VERIFIED', 'Confirm your email in Profile first.');
      const month = /^\d{4}-\d{2}$/.test(String(p.month ?? '')) ? String(p.month) : null;
      if (!month) fail('INVALID_MONTH', 'Use YYYY-MM.');
      const last = me.lastStatementSendAt ? Date.parse(me.lastStatementSendAt) : 0;
      if (Date.now() - last < 60_000) fail('TOO_SOON', 'We just sent one. Check your inbox, or try again in a minute.');
      await client.models.User.update({ id: sub, lastStatementSendAt: new Date().toISOString() });
      const { LambdaClient, InvokeCommand } = await import('@aws-sdk/client-lambda');
      await new LambdaClient({}).send(new InvokeCommand({ FunctionName: process.env.MONTHLY_STATEMENTS_FN!, InvocationType: 'Event', Payload: Buffer.from(JSON.stringify({ mode: 'single', userId: sub, month })) }));
      return { ok: true, email: me.email };
    }

    // ---------------- WhatsApp account link ----------------
    case 'whatsAppLinkPreview': case 'linkWhatsApp': case 'whatsAppStatus': case 'unlinkWhatsApp':
      return whatsAppLinkAction(client, me, sub, action, p);

    // ---------------- F8 privacy ----------------
    case 'privacyGet':
      return { analytics: me.privacyAnalytics ?? true, storefrontSearch: me.privacyStorefrontSearch ?? true, deliveryLocation: me.privacyDeliveryLocation ?? true, offers: me.privacyOffers ?? false };
    case 'privacySet': {
      const map: Record<string, string> = { analytics: 'privacyAnalytics', storefrontSearch: 'privacyStorefrontSearch', deliveryLocation: 'privacyDeliveryLocation', offers: 'privacyOffers' };
      const patch: Record<string, boolean> = {};
      for (const [k, f] of Object.entries(map)) if (typeof p[k] === 'boolean') patch[f] = p[k];
      await client.models.User.update({ id: sub, ...patch });
      return { ok: true };
    }
    case 'dataExport': {
      // The archive holds everything on the account, so it only goes to an email the owner has confirmed.
      if (!me.email || me.isEmailVerified !== true) fail('EMAIL_NOT_VERIFIED', 'Confirm your email in Profile first, so we know where to send your data.');
      const { data: prev } = await client.models.DataExportRequest.dataExportsByUser({ userId: sub });
      const open = prev.find((r: any) => r.status === 'REQUESTED' || r.status === 'PROCESSING');
      if (open) return { status: 'REQUESTED', requestedAt: open.requestedAt };
      const { data: r } = await client.models.DataExportRequest.create({ userId: sub, participants: [sub], status: 'REQUESTED', email: me.email ?? null, requestedAt: now.toISOString() });
      await client.models.ExceptionCase.create({ kind: 'DATA_EXPORT', severity: 'LOW', status: 'OPEN', userId: sub, summary: 'NDPA data export requested · send within 72h', suggestedAction: 'Run the export job and email the archive', createdAt: now.toISOString() });
      await createActivityRecord(client, sub, 'PAYMENT', 'Data export requested', `We’ll email ${me.email ?? 'you'} within 72 hours.`);
      return { status: r.status, requestedAt: r.requestedAt };
    }
  }
  return undefined;
}

const PAID_WITH: Record<string, string> = { CARD: 'Card', USSD: 'USSD', BANK_TRANSFER: 'Bank transfer', OPAY: 'OPay' };
const sha = (s: string) => createHash('sha256').update(s).digest('hex');
export const toNgE164 = (raw: unknown): string | null => {
  const d = String(raw ?? '').replace(/\D/g, '');
  const local = d.startsWith('234') ? d.slice(3) : d.startsWith('0') ? d.slice(1) : d;
  return /^[789]\d{9}$/.test(local) ? `+234${local}` : null;
};
const publicTp = (t: any) => ({ id: t.id, agreementId: t.agreementId, name: t.name, phoneLast4: t.phoneE164.slice(-4), relationship: t.relationship, canReport: t.canReport, canRelease: t.canRelease, status: t.status, reportReason: t.reportReason, actedAt: t.actedAt });

async function ownedAgreement(client: any, sub: string, id: string) {
  const { data: ag } = await client.models.Agreement.get({ id });
  if (!ag || !isParticipant(ag, sub)) fail('NOT_FOUND');
  return ag;
}
async function ownTp(client: any, sub: string, id: string) {
  const { data: tp } = await client.models.TrustedPerson.get({ id });
  if (!tp || tp.ownerId !== sub) fail('NOT_FOUND');
  return tp;
}

/** Separate fields inside AWSJSON would otherwise race on independent switches. Use a conditional snapshot. */
async function savePreferences(client: any, me: any, sub: string, all: Record<string, unknown>) {
  const version = me.notificationPreferencesVersion;
  const condition = version == null ? { notificationPreferencesVersion: { attributeExists: false } } : { notificationPreferencesVersion: { eq: version } };
  const result = await client.graphql({ query: `mutation SetNotifications($input: UpdateUserInput!, $condition: ModelUserConditionInput) { updateUser(input: $input, condition: $condition) { id } }`, variables: { input: { id: sub, notificationPreferences: JSON.stringify(all), notificationPreferencesVersion: (version ?? 0) + 1 }, condition } });
  if (result.errors?.length) fail('CHANGED', 'Your settings changed. Refresh and try again.');
}

