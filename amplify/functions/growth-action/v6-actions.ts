import { retainerAlertTarget } from '../shared/retainer-reminders';
import { completionFollowupId } from '../shared/completed-deal-followup';
import { restockStorefrontHandle } from '../shared/restock-watch';
import { businessBooks, saveBusinessExpense } from '../shared/business-books';
import { createHash, randomBytes, randomInt } from 'node:crypto';
import { createActivityRecord } from '../shared/activity.utils';
import { fail, isParticipant } from '../shared/auth.utils';
import { RULES } from '../shared/rules';
import { nigerianBanks } from '../shared/banks';
import { buildStatement } from '../shared/statement';
import { cancelAction } from '../shared/cancel';
import { notificationPreferences, notificationAvailability } from '../shared/notification-preferences';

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
  if (['acceptBuyerInvitation', 'acceptAsSeller', 'cancelOptions', 'cancelNow', 'cancelRequest', 'cancelRespond', 'cancelWithdraw', 'cancelNoDelivery', 'refundStatus'].includes(action)) return cancelAction(client, sub, action, p);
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
      let agreementId: string | null = null;
      if (activity.entityId) {
        const a = await client.models.Agreement.get({ id: activity.entityId });
        if (a.errors?.length) fail('LOOKUP_FAILED');
        if (a.data && isParticipant(a.data, sub)) {
          agreementId = a.data.id;
          if (a.data.senderId === sub && activity.id === completionFollowupId(a.data.id, sub)) {
            const seller = await client.models.User.get({ id: a.data.recipientId });
            if (seller.errors?.length) fail('LOOKUP_FAILED');
            const name = [seller.data?.legalFirstName ?? seller.data?.firstName,
              seller.data?.legalLastName ?? seller.data?.lastName].filter(Boolean).join(' ');
            return { activity: { ...activity, isRead: true }, agreementId, completionFollowup: true,
              counterpartyName: name === 'Pending Verification' ? null : name || null };
          }
        }
      }
      return { activity: { ...activity, isRead: true }, agreementId };
    }
    case 'registerDevice': {
      if (!/^[a-f0-9]{64}$/.test(p.installationId ?? '')) fail('INVALID_DEVICE');
      const result = await client.models.User.update({ id: sub, deviceInstallationHash: sha(`device:${p.installationId}`) });
      if (result.errors?.length) fail('DEVICE_REGISTRATION_FAILED');
      return { ok: true };
    }
    case 'notificationGet': return { preferences: notificationPreferences(me.notificationPreferences), available: notificationAvailability(), shopReminders: me.shopRemindersOff !== true };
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
      // Separate fields inside AWSJSON would otherwise race on independent switches. Use a conditional snapshot.
      const preferences = { ...notificationPreferences(me.notificationPreferences), [p.channel]: p.enabled };
      const version = me.notificationPreferencesVersion;
      const condition = version == null ? { notificationPreferencesVersion: { attributeExists: false } } : { notificationPreferencesVersion: { eq: version } };
      const result = await client.graphql({ query: `mutation SetNotifications($input: UpdateUserInput!, $condition: ModelUserConditionInput) { updateUser(input: $input, condition: $condition) { id } }`, variables: { input: { id: sub, notificationPreferences: JSON.stringify(preferences), notificationPreferencesVersion: (version ?? 0) + 1 }, condition } });
      if (result.errors?.length) fail('CHANGED', 'Your settings changed. Refresh and try again.');
      return { preferences, available: notificationAvailability() };
    }
    case 'recipientTrust': {
      if (!/^\d{10}$/.test(p.accountNumber ?? '') || !/^[A-Za-z0-9_-]{2,12}$/.test(p.bankCode ?? '')) fail('INVALID_ACCOUNT');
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
      const fields = {
        name, phoneE164: phone, relationship: rel, canReport: p.canReport !== false, canRelease: !!p.canRelease,
        tokenHash: sha(token), linkExpiresAt: new Date(now.getTime() + 21 * 86_400_000).toISOString(), status: 'INVITED' as const,
        checks: [], codeRevealedAt: null, reportReason: null, reportPhotoKeys: [], actedAt: null,
      };
      const { data: existing } = await client.models.TrustedPerson.trustedPeopleByAgreement({ agreementId: ag.id });
      for (const t of existing.filter((t: any) => t.status !== 'REVOKED')) await client.models.TrustedPerson.update({ id: t.id, status: 'REVOKED' });
      const { data: tp } = await client.models.TrustedPerson.create({ ownerId: sub, agreementId: ag.id, participants: [sub], ...fields });
      await client.models.Agreement.update({ id: ag.id, trustedPersonId: tp.id, lastUpdatedBy: sub });
      const link = `${process.env.PUBLIC_WEB_BASE ?? 'https://cleerpayments.com'}/t/${token}`;
      const { getMessaging } = await import('../shared/providers/messaging-provider');
      await getMessaging().sendSms(phone, `Cleer: ${me.firstName} asked you to receive and check a delivery for them. Open ${link} . Only give the rider the code after you have checked the item.`);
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
        account: { number: process.env.BANK_CHECK_ACCOUNT_NUMBER, bank: process.env.BANK_CHECK_BANK_NAME, name: process.env.BANK_CHECK_ACCOUNT_NAME ?? 'Cleer Verify' },
      };
    }
    case 'bankCheckStatus': {
      const { data: bc } = await client.models.BankCheck.get({ id: p.id });
      if (!bc || bc.userId !== sub) fail('NOT_FOUND');
      if (bc.status === 'PENDING' && Date.parse(bc.expiresAt) < now.getTime()) {
        await client.models.BankCheck.update({ id: bc.id, status: 'EXPIRED' }); return { status: 'EXPIRED' };
      }
      return { status: bc.status, senderAccountName: bc.senderAccountName, last4: bc.senderAccountLast4, bankName: bc.bankName };
    }

    // ---------------- F7 receipts + statements ----------------
    case 'receipt': {
      const ag = await ownedAgreement(client, sub, p.agreementId);
      if (!['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED', 'DISPUTED', 'CANCELLED', 'REJECTED'].includes(ag.status)) fail('NO_RECEIPT', 'A receipt is available once the agreement is funded.');
      const { data: tx } = await client.models.Transaction.list({ filter: { agreementId: { eq: ag.id } }, limit: 50 });
      const charge = tx.find((t: any) => t.type === 'CHARGE' && t.status === 'SUCCESSFUL');
      const out = ag.senderId === sub;
      const fee = Math.round(ag.amount * RULES.fees.gatewayRate);
      const feePaidByMe = ag.feeWaived ? false : (ag.feeBearer ?? 'SENDER') === (out ? 'SENDER' : 'RECIPIENT') || ag.feeBearer === 'SPLIT';
      return {
        code: ag.shortCode, item: ag.description, amount: ag.amount, direction: out ? 'OUT' : 'IN', status: ag.status,
        fundedAt: charge?.createdAt ?? ag.createdAt, paidWith: charge?.paymentMethod ?? null,
        gatewayFee: ag.feeWaived ? 0 : fee, feeBearer: ag.feeWaived ? 'WAIVED' : (ag.feeBearer ?? 'SENDER'), cleerFee: 0,
        total: out ? ag.amount + (feePaidByMe ? (ag.feeBearer === 'SPLIT' ? fee / 2 : fee) : 0) : ag.amount,
        deliveryMethod: ag.deliveryMethod ?? null, milestones: ag.disbursementType === 'MILESTONES',
        // v7 — refund lines for cancelled agreements
        cancelReason: ag.cancelReason ?? null,
        refunds: ['CANCELLED', 'REJECTED'].includes(ag.status) ? (await client.models.Refund.list({ filter: { agreementId: { eq: ag.id } } })).data.map((r: any) => ({ amount: r.amount, status: r.status, feeKept: r.feeKept ?? 0, feeRefunded: !!r.feeRefunded, createdAt: r.createdAt })) : [],
      };
    }
    case 'statement': {
      if (!/^\d{4}-\d{2}$/.test(String(p.month ?? ''))) fail('INVALID_MONTH', 'Use YYYY-MM.');
      return buildStatement(client, sub, String(p.month)); // shared with the monthly email job
    }
    case 'businessBooks':
      return businessBooks(client, sub, p.month);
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
      const month = /^\d{4}-\d{2}$/.test(String(p.month ?? '')) ? String(p.month) : null;
      if (!month) fail('INVALID_MONTH', 'Use YYYY-MM.');
      const last = me.lastStatementSendAt ? Date.parse(me.lastStatementSendAt) : 0;
      if (Date.now() - last < 60_000) fail('TOO_SOON', 'We just sent one. Check your inbox, or try again in a minute.');
      await client.models.User.update({ id: sub, lastStatementSendAt: new Date().toISOString() });
      const { LambdaClient, InvokeCommand } = await import('@aws-sdk/client-lambda');
      await new LambdaClient({}).send(new InvokeCommand({ FunctionName: process.env.MONTHLY_STATEMENTS_FN!, InvocationType: 'Event', Payload: Buffer.from(JSON.stringify({ mode: 'single', userId: sub, month })) }));
      return { ok: true, email: me.email };
    }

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
