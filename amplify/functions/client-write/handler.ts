import { hostedCardsEnabled } from '../shared/payment-capabilities';
import { chatAccepted, canSendChat } from '../shared/chat-policy';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/client-write';
import type { Schema } from '../../data/resource';
import { randomUUID } from 'node:crypto';
import { GetObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import { agreementForKey, isProofKey, ownerFolderOf } from '../shared/proof-access';
import { caller, fail, isBuyer, isParticipant, isSeller } from '../shared/auth.utils';
import { assertPayable } from '../shared/payment-eligibility';
import { createHostedLink, HOSTED_PREFIX } from '../shared/flutterwave-v3';
import { feeShares } from '../shared/level-perks';
import { gatewayFeeFor } from '../shared/rules';
import { checkAgreementUpdate, checkMilestoneUpdate, checkStatic } from '../shared/write-guard-rules';
import { agreementPatch, deliveryRoleRefusal, milestoneCreateInput, milestonePatch, needsVerifiedFunding, transactionCreateInput, transactionUpdateRefusal } from '../shared/client-write-rules';
import { moveAgreement } from '../shared/agreement-state';
import { evaluateCharge, isChargeSuccessful, verifyAgreementFunding } from '../shared/funding-check';
import { createFundingDeps } from '../shared/funding-deps';
import { getAccessToken, verifyCharge } from '../shared/flutterwave.client';
import { requireReleaseAuthentication } from '../shared/release-auth';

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
    case 'paymentCustomer': {
      const result = await client.models.User.get({ id: sub });
      if (result.errors?.length || !result.data) fail('USER_NOT_FOUND');
      return JSON.stringify({ id: env.AMPLIFY_DATA_BUSINESS_ENV === 'prod' ? result.data.paymentCustomerLiveId : result.data.paymentCustomerSandboxId });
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
    case 'releaseFunds': {
      const { data: agreement } = await client.models.Agreement.get({ id: input.agreementId });
      if (!agreement || !isBuyer(agreement, sub)) fail('FORBIDDEN', 'Only the buyer can release funds.');
      const to = 'PROCESSING_RELEASE';
      const change = { id: agreement.id, status: to };
      refuse(checkAgreementUpdate(change, agreement as any, sub));
      if (agreement.status === to) return JSON.stringify({ id: agreement.id });
      // Reauthentication is bound to the caller and this operation; a local biometric flag cannot bypass it.
      await requireReleaseAuthentication(sub, input.password, input.totp);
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
    case 'updateAgreement': {
      const { data: stored } = await client.models.Agreement.get({ id: input.id });
      if (!stored || !isParticipant(stored, sub)) fail('NOT_FOUND');
      const a: any = stored;
      refuse(checkAgreementUpdate(input, a, sub));
      refuse(deliveryRoleRefusal(input, a, isSeller(a, sub)));
      const to = input.status ?? a.status;
      if (to === 'PROCESSING_RELEASE' && a.status !== to) fail('REAUTH_REQUIRED', 'Use the release confirmation flow.');
      if (needsVerifiedFunding(a.status, to)) {
        const funding = await verifyAgreementFunding(a, createFundingDeps(client, await token(), env.AMPLIFY_DATA_BUSINESS_ENV!));
        if (!funding.ok) fail('PAYMENT_NOT_CONFIRMED', 'We haven’t received confirmation of this payment yet.');
      }
      const moved = await moveAgreement(client, a, to, agreementPatch(input, a, now), sub);
      if (!moved) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
      return JSON.stringify({ id: a.id });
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
      const { data: parent } = await client.models.Agreement.get({ id: input.agreementId });
      if (!parent || !isParticipant(parent, sub)) fail('NOT_FOUND');
      const { data, errors } = await client.models.Transaction.create(transactionCreateInput(input, sub) as any);
      if (errors?.length || !data) fail('CREATE_FAILED');
      return JSON.stringify({ id: data!.id });
    }
    case 'updateTransaction': {
      const { data: stored } = await client.models.Transaction.get({ id: input.id });
      if (!stored) fail('NOT_FOUND');
      refuse(transactionUpdateRefusal(input.status, stored as any, sub));
      if (input.status === 'SUCCESSFUL' && stored!.status === 'PENDING') {
        const { data: agreement } = await client.models.Agreement.get({ id: stored!.agreementId });
        const charge = stored!.flutterwaveId.startsWith('van_') ? null : (await verifyCharge(stored!.flutterwaveId, await token(), env.AMPLIFY_DATA_BUSINESS_ENV!))?.data;
        // Bank transfers settle by webhook. Anything unverified keeps its status, and the app sees that when it reads the row.
        if (!charge || !isChargeSuccessful(charge) || !agreement || !evaluateCharge(charge, agreement as any, stored!.reference).ok) return JSON.stringify({ id: stored!.id });
      }
      if (input.status && input.status !== stored!.status) await client.models.Transaction.update({ id: stored!.id, status: input.status });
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
      const shares = feeShares(agreement.amount, agreement.feeBearer);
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
