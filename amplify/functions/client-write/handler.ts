import { callerContact } from '../shared/caller-contact';
import { contactRefresh, profileFromClaims } from '../shared/contact-verification';
import { hostedCardsEnabled } from '../shared/payment-capabilities';
import { chatAccepted, canSendChat } from '../shared/chat-policy';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/client-write';
import type { Schema } from '../../data/resource';
import { ownTransactionByReference } from '../shared/collection-attempt';
import { refreshCollection } from '../shared/collection-refresh';
import { randomUUID, createHash } from 'node:crypto';
import { GetObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import { agreementForKey, isProofKey, ownerFolderOf } from '../shared/proof-access';
import { caller, fail, isBuyer, isParticipant, isSeller } from '../shared/auth.utils';
import { assertPayable } from '../shared/payment-eligibility';
import { createHostedLink, HOSTED_PREFIX } from '../shared/flutterwave-v3';
import { feeShares } from '../shared/level-perks';
import { gatewayFeeFor, inspectionWindowMs } from '../shared/rules';
import { checkAgreementUpdate, checkMilestoneUpdate, checkStatic } from '../shared/write-guard-rules';
import { agreementPatch, deliveryRoleRefusal, milestoneCreateInput, milestonePatch, needsVerifiedFunding, transactionCreateInput } from '../shared/client-write-rules';
import { moveAgreement } from '../shared/agreement-state';
import { notifyInvitee } from '../shared/agreement-invite';
import { agreementOptionsPatch, buildDraft, newShortCode } from '../shared/agreement-create';
import { verifyAgreementFunding } from '../shared/funding-check';
import { createFundingDeps } from '../shared/funding-deps';
import { getAccessToken } from '../shared/flutterwave.client';
import { sellerSplitPayout } from '../shared/collaborator-payouts';
import { adoptLegacyCustomer } from '../shared/payment-customer';
import { requireReleaseApproval, setPin, pinStatus, pinPepper, pinEnforced } from '../shared/pin';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const token = () => getAccessToken({
  clientId: env.AMPLIFY_DATA_BUSINESS_ENV === 'prod' ? env.FLW_PROD_CLIENT_ID! : env.FLW_SANDBOX_CLIENT_ID!,
  clientSecret: env.AMPLIFY_DATA_BUSINESS_ENV === 'prod' ? env.FLW_PROD_CLIENT_SECRET! : env.FLW_SANDBOX_CLIENT_SECRET!,
  businessEnv: env.AMPLIFY_DATA_BUSINESS_ENV!,
});

const refuse = (reason: string | null) => { if (reason) fail(reason, 'This action isn’t allowed right now. Pull to refresh.'); };

/**
 * clientWrite(action, input): the app's only way to change money records once direct writes are locked.
 * The rules are the same ones the API guard uses, plus checks that need Flutterwave.
 */
export const handler = async (event: any): Promise<string> => {
  const { sub } = caller(event);
  const input = typeof event.arguments.input === 'string' ? JSON.parse(event.arguments.input) : (event.arguments.input ?? {});
  const now = Date.now();

  switch (event.arguments.action) {
    case 'syncProfile': {
      const { data: existing, errors } = await client.models.User.get({ id: sub });
      if (errors?.length) fail('PROFILE_LOOKUP_FAILED');
      let profile = existing;
      if (!profile) {
        const inputProfile = profileFromClaims(sub, await callerContact(event, sub), input.identityId);
        const created = await client.models.User.create(inputProfile);
        profile = created.data;
        if (created.errors?.length || !profile) {
          const retry = await client.models.User.get({ id: sub });
          if (!retry.data) fail('PROFILE_CREATE_FAILED');
          profile = retry.data;
        }
      } else {
        // Verification can happen after the profile exists (a phone verified after email signup, a changed email).
        // Cognito is authoritative; if it can't be read, sign-in continues with the stored profile.
        let claims: Record<string, any> | null = null;
        try { claims = await callerContact(event, sub); } catch { claims = null; }
        const patch = claims ? contactRefresh(profile, claims) : {};
        if (Object.keys(patch).length) {
          const updated = await client.models.User.update({ id: sub, ...patch } as any);
          if (!updated.errors?.length && updated.data) profile = updated.data;
        }
      }
      return JSON.stringify(profile);
    }
    case 'paymentCustomer': {
      const result = await client.models.User.get({ id: sub });
      if (result.errors?.length || !result.data) fail('USER_NOT_FOUND');
      const current = env.AMPLIFY_DATA_BUSINESS_ENV === 'prod' ? result.data.paymentCustomerLiveId : result.data.paymentCustomerSandboxId;
      if (current) return JSON.stringify({ id: current });
      // Older accounts keep the customer in the legacy field: adopt it only once Flutterwave proves it is this account's.
      const adopted = await adoptLegacyCustomer({ client, sub, legacyId: (result.data as any).flutterwaveCustomerId,
        businessEnv: env.AMPLIFY_DATA_BUSINESS_ENV!, accessToken: token });
      return JSON.stringify({ id: adopted ?? null });
    }
    case 'agreementContext': {
      const ids = Array.isArray(input.ids) ? [...new Set(input.ids)] : [];
      if (!ids.length || ids.length > 100 || ids.some(id => typeof id !== 'string')) fail('INVALID_REQUEST');
      const users = new Map<string, any>();
      const name = async (id: string | null | undefined) => {
        if (!id) return null;
        if (!users.has(id)) { const r = await client.models.User.get({ id }); if (r.errors?.length) fail('LOOKUP_FAILED'); users.set(id, r.data); }
        const u = users.get(id); if (!u) return null;
        const first = u.legalFirstName || u.firstName, last = u.legalLastName || u.lastName;
        if (first === 'Pending' && last === 'Verification') return null;
        return `${first || ''} ${last || ''}`.trim() || null;
      };
      const result: Record<string, any> = {};
      for (const id of ids as string[]) {
        const r = await client.models.Agreement.get({ id });
        if (r.errors?.length) fail('LOOKUP_FAILED');
        const a = r.data;
        if (!a || !isParticipant(a, sub)) fail('NOT_FOUND');
        result[id] = { senderId: a.senderId, recipientId: a.recipientId, initiatorId: a.initiatorId,
          senderName: await name(a.senderId), recipientName: await name(a.recipientId), initiatorName: await name(a.initiatorId),
          chatAccepted: chatAccepted(a), canSendChat: canSendChat(a) };
      }
      return JSON.stringify(result);
    }
    case 'splitPayoutDetails':
    case 'saveSplitPayee':
    case 'removeSplitPayee':
      return JSON.stringify(await sellerSplitPayout(client, sub, input, event.arguments.action, s => requireReleaseApproval(client, s, input, { pepper: pinPepper(process.env), strict: pinEnforced(process.env) })));
    case 'pinStatus':
      return JSON.stringify(await pinStatus(client, sub));
    case 'setPin':
      return JSON.stringify(await setPin(client, sub, input, pinPepper(process.env)));
    case 'releaseFunds': {
      const { data: agreement } = await client.models.Agreement.get({ id: input.agreementId });
      if (!agreement || !isBuyer(agreement, sub)) fail('FORBIDDEN', 'Only the buyer can release funds.');
      const to = 'PROCESSING_RELEASE';
      const change = { id: agreement.id, status: to };
      refuse(checkAgreementUpdate(change, agreement as any, sub));
      if (agreement.status === to) return JSON.stringify({ id: agreement.id });
      // Reauthentication is bound to the caller and this operation; a local biometric flag cannot bypass it.
      await requireReleaseApproval(client, sub, input, { pepper: pinPepper(process.env), strict: pinEnforced(process.env) });
      if (input.milestoneId) {
        const { data: milestone } = await client.models.Milestone.get({ id: input.milestoneId });
        if (!milestone || milestone.agreementId !== agreement.id || agreement.activeMilestoneId !== milestone.id) fail('NOT_FOUND');
        refuse(checkMilestoneUpdate({ id: milestone.id, status: to }, milestone as any, agreement as any, sub));
        const result: any = await client.graphql({ query: `mutation ReleaseMilestone($input: UpdateMilestoneInput!, $condition: ModelMilestoneConditionInput) { updateMilestone(input: $input, condition: $condition) { id } }`, variables: {
          input: { id: milestone.id, status: to, lastUpdatedBy: sub, ...milestonePatch({ status: to }, milestone as any, now) }, condition: { status: { eq: milestone.status } },
        } });
        if (result.errors?.length) fail('CHANGED', 'This milestone changed. Refresh and try again.');
        return JSON.stringify({ id: milestone.id });
      }
      if (agreement.disbursementType === 'MILESTONES') fail('MILESTONE_REQUIRED');
      if (!(await moveAgreement(client, agreement, to, agreementPatch(change, agreement as any, now), sub))) fail('CHANGED');
      return JSON.stringify({ id: agreement.id });
    }
    case 'updateAgreement': return applyAgreementUpdate(input, sub, now);
    case 'createAgreement': {
      // One round trip for create → draft options → milestones → publish. Every step runs the same rule as the
      // separate calls (checkStatic for create and milestones, applyAgreementUpdate for publishing).
      const built = buildDraft(input.agreement ?? {}, input.milestones, sub, now);
      if ('refusal' in built) refuse(built.refusal);
      const { draft, milestones, publishTo } = built as Exclude<typeof built, { refusal: string }>;
      if (draft.initiatorRole === 'RECIPIENT') {
        // A seller can only be paid into an account they own.
        const { data: payout } = await client.models.PayoutDestination.get({ accountNumber: draft.recipientAccountNumber, bankCode: draft.recipientBankCode });
        if (!payout || payout.userId !== sub) fail('PAYOUT_NOT_YOURS', 'Choose one of your own payout accounts.');
      }
      let shortCode = typeof input.agreement?.shortCode === 'string' && /^[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$/.test(input.agreement.shortCode) ? input.agreement.shortCode : newShortCode();
      for (let i = 0; ; i++) {
        const { data: taken } = await client.models.Agreement.listAgreementByShortCode({ shortCode }, { limit: 1 });
        if (!taken?.length) break;
        if (i >= 4) fail('CODE_UNAVAILABLE', 'Please try again.');
        shortCode = newShortCode();
      }
      const create = { ...draft, shortCode, ...agreementOptionsPatch(input.options ?? {}) };
      refuse(checkStatic('createAgreement', { input: create }, sub));
      const created = await client.models.Agreement.create(create as any);
      if (created.errors?.length || !created.data) {
        console.error('CREATE_AGREEMENT_FAILED', JSON.stringify(created.errors ?? []).slice(0, 2000));
        fail('CREATE_FAILED', 'We couldn’t create this agreement. Please try again.');
      }
      const id = created.data!.id;
      const results = await Promise.all(milestones.map(async (m) => {
        const mInput = { ...m, agreementId: id, status: 'PENDING' };
        refuse(checkStatic('createMilestone', { input: mInput }, sub));
        const r = await client.models.Milestone.create(milestoneCreateInput(mInput, draft.participants) as any);
        return !r.errors?.length && !!r.data;
      }));
      // The draft stays unpublished if any milestone failed: never publish a milestone deal with missing milestones.
      if (results.some(ok => !ok)) fail('CREATE_FAILED', 'We couldn’t save the milestones. Please try again.');
      await applyAgreementUpdate({ id, status: publishTo }, sub, now);
      return JSON.stringify({ id, shortCode, status: publishTo });
    }
    case 'updateMilestone': {
      const { data: stored } = await client.models.Milestone.get({ id: input.id });
      if (!stored || !(stored.participants ?? []).includes(sub)) fail('NOT_FOUND');
      const { data: parent } = await client.models.Agreement.get({ id: stored!.agreementId });
      if (input.status === 'PROCESSING_RELEASE' && stored.status !== input.status) fail('REAUTH_REQUIRED', 'Use the release confirmation flow.');
      refuse(checkMilestoneUpdate(input, stored as any, parent as any, sub));
      const { errors } = await client.models.Milestone.update({ id: stored!.id, status: input.status ?? stored!.status, lastUpdatedBy: sub, ...milestonePatch(input, stored as any, now) });
      if (errors?.length) fail('CHANGED', 'This milestone just changed. Pull to refresh.');
      return JSON.stringify({ id: stored!.id });
    }
    case 'createMilestone': {
      refuse(checkStatic('createMilestone', { input: { ...input, status: input.status ?? 'PENDING' } }, sub));
      const { data: parent } = await client.models.Agreement.get({ id: input.agreementId });
      if (!parent || parent.initiatorId !== sub || parent.status !== 'DRAFT') fail('NOT_ALLOWED', 'Milestones are set when the agreement is created.');
      const { data, errors } = await client.models.Milestone.create(milestoneCreateInput(input, parent!.participants as string[]) as any);
      if (errors?.length || !data) fail('CREATE_FAILED');
      return JSON.stringify({ id: data!.id });
    }
    case 'createTransaction': {
      const parentResult = await client.models.Agreement.get({ id: input.agreementId });
      if (parentResult.errors?.length) fail('LOOKUP_FAILED');
      const parent = parentResult.data;
      if (!parent || !isParticipant(parent, sub) || parent.senderId !== sub) fail('NOT_FOUND');
      if (typeof input.reference !== 'string' || !/^[A-Za-z0-9_-]{8,100}$/.test(input.reference)) fail('INVALID_PAYMENT');
      const registered = await ownTransactionByReference(client, input.reference, parent!.id, sub);
      if (registered) {
        // The proxy can't tell card/USSD/OPay apart for /charges and records USSD; the payer's app knows the method.
        // Label only (never amounts or IDs), and only while still pending.
        const declared = input.paymentMethodType;
        if (registered.status === 'PENDING' && registered.paymentMethodType !== 'BANK_TRANSFER' && ['CARD', 'USSD', 'OPAY'].includes(declared) && registered.paymentMethodType !== declared) {
          try { await (client as any).graphql({ query: `mutation LabelCollection($input: UpdateTransactionInput!, $condition: ModelTransactionConditionInput) { updateTransaction(input: $input, condition: $condition) { id } }`,
            variables: { input: { id: registered.id, paymentMethodType: declared }, condition: { status: { eq: 'PENDING' } } } }); } catch { /* label only; settlement is unaffected */ }
        }
        return JSON.stringify({ id: registered.id });
      }
      await assertPayable(client, parent, sub);
      if (typeof input.reference !== 'string' || !/^[A-Za-z0-9_-]{8,100}$/.test(input.reference) || typeof input.flutterwaveId !== 'string' || !/^[A-Za-z0-9_-]{1,150}$/.test(input.flutterwaveId)) fail('INVALID_PAYMENT');
      const id = `TX-${createHash('sha256').update(`${env.AMPLIFY_DATA_BUSINESS_ENV}:${input.flutterwaveId}:${input.reference}`).digest('hex')}`;
      const existing = await client.models.Transaction.get({ id });
      if (existing.errors?.length) fail('LOOKUP_FAILED');
      if (existing.data) {
        if (existing.data.agreementId !== parent!.id || (existing.data as any).owner !== sub) fail('PAYMENT_ALREADY_BOUND');
        return JSON.stringify({ id });
      }
      const normalized = { ...input, id, currency: parent!.currency, amount: parent!.amount, cleerFee: 0, gatewayFee: gatewayFeeFor(parent!.amount) };
      const { data, errors } = await client.models.Transaction.create(transactionCreateInput(normalized, sub) as any);
      if (errors?.length || !data) fail('CREATE_FAILED');
      return JSON.stringify({ id: data!.id });
    }
    case 'updateTransaction': {
      const result = await client.models.Transaction.get({ id: input.id });
      if (result.errors?.length) fail('LOOKUP_FAILED');
      const stored = result.data;
      if (!stored || (stored as any).owner !== sub) fail('NOT_FOUND');
      // Status and charge ID supplied by the phone are hints only. A timeout/cancel tap cannot erase money.
      await refreshCollection(client, stored!.id, await token(), env.AMPLIFY_DATA_BUSINESS_ENV!);
      return JSON.stringify({ id: stored!.id });
    }
    case 'proofUrl': {
      const key = String(input.key ?? '');
      if (!isProofKey(key)) fail('INVALID_KEY');
      const { data: me } = await client.models.User.get({ id: sub });
      if (ownerFolderOf(key) !== me?.identityId) {
        const agreementId = await agreementForKey(client, key);
        const { data: a } = agreementId ? await client.models.Agreement.get({ id: agreementId }) : { data: null };
        if (!a || !isParticipant(a, sub)) fail('NOT_FOUND');
      }
      const url = await getSignedUrl(new S3Client({}), new GetObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key }), { expiresIn: 300 });
      return JSON.stringify({ id: key, url });
    }
    case 'startHostedCheckout': {
      if (!hostedCardsEnabled()) fail('PAYMENT_METHOD_UNAVAILABLE', 'Please choose bank transfer or USSD.');
      const { data: a } = await client.models.Agreement.get({ id: input.agreementId });
      await assertPayable(client, a, sub);
      const agreement = a!;
      if (!isBuyer(agreement, sub)) fail('FORBIDDEN', 'Only the buyer pays.');
      const redirect = new URL(String(input.redirectUrl));
      const hosts = (process.env.CHECKOUT_REDIRECT_HOSTS ?? '').split(',').map((h) => h.trim());
      if (redirect.protocol !== 'https:' || !hosts.includes(redirect.host)) fail('INVALID_REDIRECT', 'This payment page isn’t allowed.');
      const { data: me } = await client.models.User.get({ id: sub });
      if (!me) fail('NOT_FOUND');
      const shares = feeShares(agreement.amount, agreement.feeBearer, agreement.feeWaived);
      const amount = Math.round((agreement.amount + shares.buyer) * 100) / 100;
      const idPart = agreement.id.replace(/[^a-zA-Z0-9]/g, '').slice(0, 8);
      const reference = `${idPart}${randomUUID().replace(/-/g, '').slice(0, 16)}`;
      const flutterwaveId = `${HOSTED_PREFIX}${reference}`;
      const { errors } = await client.models.Transaction.create({ agreementId: agreement.id, reference, flutterwaveId, amount, currency: agreement.currency, cleerFee: 0, gatewayFee: gatewayFeeFor(agreement.amount), paymentMethodType: 'CARD', status: 'PENDING', owner: sub } as any);
      if (errors?.length) fail('CREATE_FAILED');
      const link = await createHostedLink({ reference, amount, currency: agreement.currency, redirectUrl: redirect.toString(), agreementId: agreement.id,
        customer: { email: me!.email ?? `no-email+${sub}@${process.env.CHECKOUT_NO_EMAIL_DOMAIN}`, name: `${me!.firstName} ${me!.lastName}`, phone: me!.phoneNumber } });
      return JSON.stringify({ id: flutterwaveId, link, reference, amount });
    }
    default:
      return fail('UNKNOWN_ACTION');
  }
};

/** Every agreement change from the app, including publishing a new draft, goes through these checks. */
async function applyAgreementUpdate(input: any, sub: string, now: number): Promise<string> {
  const { data: stored } = await client.models.Agreement.get({ id: input.id });
  if (!stored || !isParticipant(stored, sub)) fail('NOT_FOUND');
  const a: any = stored;
  refuse(checkAgreementUpdate(input, a, sub));
  refuse(deliveryRoleRefusal(input, a, isSeller(a, sub)));
  const to = input.status ?? a.status;
  if (a.bookingStartsAt && a.status === 'IN_PROGRESS' && to === 'READY_FOR_RELEASE') {
    if (!isSeller(a, sub) || Date.parse(a.bookingStartsAt) > now) {
      fail('BOOKING_NOT_COMPLETED', 'The seller can mark the service done after the appointment starts.');
    }
  }
  if (to === 'PROCESSING_RELEASE' && a.status !== to) fail('REAUTH_REQUIRED', 'Use the release confirmation flow.');
  if (needsVerifiedFunding(a.status, to)) {
    const funding = await verifyAgreementFunding(a, createFundingDeps(client, await token(), env.AMPLIFY_DATA_BUSINESS_ENV!));
    if (!funding.ok) fail('PAYMENT_NOT_CONFIRMED', 'We haven’t received confirmation of this payment yet.');
  }
  const patch = agreementPatch(input, a, now);
  // A seller marking a one-time service complete starts the buyer's review window, so a silent buyer can't leave
  // the seller unpaid forever. Physical goods only release on delivery proof or the buyer's own release.
  const physical = a.category === 'physical_goods' || a.category === 'PHYSICAL_GOODS' || !!a.activeShipmentId;
  if (to === 'READY_FOR_RELEASE' && a.status === 'IN_PROGRESS' && isSeller(a, sub) && !physical && a.disbursementType !== 'MILESTONES') {
    const windowMs = inspectionWindowMs({ isPerishable: !!a.isPerishable });
    Object.assign(patch, { releaseEligibleAt: new Date(now + windowMs).toISOString(), inspectionWindowSec: Math.round(windowMs / 1000), remindersSent: [] });
  }
  const moved = await moveAgreement(client, a, to, patch, sub);
  if (!moved) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
  if (a.status === 'DRAFT' && to !== 'DRAFT') await notifyInvitee(client, a, sub);
  return JSON.stringify({ id: a.id });
}
