import { lockedHostedCheckout } from '../shared/hosted-checkout-lock';
import { milestonesOf } from '../shared/milestones-of';
import { deleteSavedCard, payWithSavedCard, rememberSaveChoice, savedCardsOffer } from '../shared/saved-cards';
import { quoteCommitFields, storedPlace, buyerMayDeclineDelivery } from '../shared/delivery-commit';
import { payoutFailure } from '../shared/seller-cash';
import { cleanPickup, cleanParcel, dropoffPlace, dropoffArea, sealAddress } from '../shared/courier-quote';
import { courierName, courierOfferRefusal, refusalFor, moveShipment } from '../shared/delivery-rules';
import { acceptPart } from '../shared/door-outcome';
import { appendDeliveryEvent } from '../shared/proof-chain';
import { createActivityRecord } from '../shared/activity.utils';
import { plainMoney } from '../shared/currency.utils';
import { callerContact } from '../shared/caller-contact';
import { computeTrust, computeLevel, recordTrustMove } from '../shared/trust';
import { contactRefresh, profileFromClaims } from '../shared/contact-verification';
import { claimNewProfileContacts, claimRefreshedContacts } from '../shared/contact-claims';
import { numberMovedTo } from '../shared/number-recovery';
import { alertContactChange, contactChanges, followPhoneChange } from '../shared/contact-change';
import { WaStore } from '../shared/wa-bot/store';
import { writeAudit } from '../shared/admin-audit';
import { bindAbroadCodesEmail, setAbroadCodes } from '../shared/account-preferences';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { hostedCardsEnabled, paymentCapabilities } from '../shared/payment-capabilities';
import { chatAccepted, canSendChat } from '../shared/chat-policy';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/client-write';
import type { Schema } from '../../data/resource';
import { ownTransactionByReference } from '../shared/collection-attempt';
import { refreshCollection } from '../shared/collection-refresh';
import { createHash } from 'node:crypto';
import { GetObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import { agreementForKey, isProofKey, ownerFolderOf, partyUploadForDeal } from '../shared/proof-access';
import { caller, fail, isBuyer, isParticipant, isSeller } from '../shared/auth.utils';
import { assertPayable } from '../shared/payment-eligibility';
import { feeShares, foreignCardExtra, waiverStands } from '../shared/level-perks';
import { settleFeeOffer } from '../shared/proposals';
import { claimGuestDeals } from '../shared/guest-deal';
import { gatewayFeeFor, inspectionWindowMs, releaseWaitMs, RULES } from '../shared/rules';
import { handoverCodeConfirmed } from '../shared/inspection';
import { payoutNameVerdict, destinationName, bankNameToCheck } from '../shared/payout-name';
import { failedPayoutCount, openDealsOnAccount, payoutAccountMissing } from '../shared/payout-hold';
import { mapLimit } from '../shared/map-limit';
import { withinRateLimit } from '../shared/rate-limit';
import { assertWithinLimit } from '../shared/limits';
import { checkAgreementUpdate, checkMilestoneUpdate, checkStatic } from '../shared/write-guard-rules';
import { agreementPatch, deliveryRoleRefusal, milestoneCreateInput, milestonePatch, needsVerifiedFunding, transactionCreateInput } from '../shared/client-write-rules';
import { passwordResetAtMs, releaseCoolOffMs } from '../shared/password-reset-guard';
import { moveAgreement } from '../shared/agreement-state';
import { listAll } from '../shared/list-all';
import { notifyInvitee } from '../shared/agreement-invite';
import { repeatInvite } from '../shared/pay-again';
import { agreementOptionsPatch, buildDraft, newShortCode, sameAccountName, stagesRefusal, BANK_DEAL_ACCEPT_MS } from '../shared/agreement-create';
import { orderTermsAtCreate } from '../shared/order-terms';
import { verifyAgreementFunding } from '../shared/funding-check';
import { createFundingDeps } from '../shared/funding-deps';
import { getAccessToken, resolveAccountName } from '../shared/flutterwave.client';
import { sellerSplitPayout } from '../shared/collaborator-payouts';
import { adoptLegacyCustomer } from '../shared/payment-customer';
import { confirmIdentity } from '../shared/release-auth';
import { callerDeviceKey, enforceBankChange, refuseWhileLocked } from '../shared/takeover-lock';
import { submitDealRating } from '../shared/deal-rating';
import { readItemIdentity, setItemIdentity, answerItemIdentity } from '../shared/item-identity';
import { claimFirstBank } from '../shared/new-bank-hold';
import { sellerPayoutDestination } from '../shared/seller-checkout';
import { reclaimPayoutAccount } from '../shared/payout-reclaim';
import { requireReleaseApproval, setPin, pinStatus, pinPepper, pinEnforced } from '../shared/pin';

/** Proof files that need the slow table lookup, per account per hour. A deal rarely has more than a dozen. */
const PROOF_LOOKUPS_PER_HOUR = 60;

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const token = () => getAccessToken({
  clientId: env.AMPLIFY_DATA_BUSINESS_ENV === 'prod' ? env.FLW_PROD_CLIENT_ID! : env.FLW_SANDBOX_CLIENT_ID!,
  clientSecret: env.AMPLIFY_DATA_BUSINESS_ENV === 'prod' ? env.FLW_PROD_CLIENT_SECRET! : env.FLW_SANDBOX_CLIENT_SECRET!,
  businessEnv: env.AMPLIFY_DATA_BUSINESS_ENV!,
});

const REFUSAL_TEXT: Record<string, string> = {
  AMOUNT_BELOW_MINIMUM: `Enter an amount of at least ₦${RULES.minDealAmount.toLocaleString('en-NG')}.`,
  DATE_IN_PAST: 'That date has already passed in Nigeria. Choose today or a later date.',
  INVALID_DATE: 'Choose a valid date.',
  INVALID_ORDER_TERMS: 'The stages changed while you were setting them. Check each stage and try again.',
  INVALID_DEPOSIT: 'Check the deposit: it must be part of the price, due on the day you start.',
  INVALID_DEPOSIT_DATES: 'Choose a start day after today and close enough to the collection day.',
  USE_DELIVERY_FLOW: 'Mark it delivered from the delivery screen, so the buyer gets proof of delivery.',
  MILESTONES_MUST_EQUAL_AMOUNT: 'The stages must add up to the deal amount.',
  INVALID_MILESTONES: 'Give each stage a name, an amount and a date (up to 20 stages).',
  INVALID_DESCRIPTION: 'Describe the deal in up to 500 characters.',
  ONLY_SELLER_CAN_MARK_READY: 'Only the seller can update progress on this stage.',
  MILESTONE_NOT_ACTIVE: 'Wait for payment and for this stage to become active, then try again.',
  PAYOUT_REQUIRED: 'Add a bank account to be paid into first.',
  SELF_AGREEMENT: 'You can’t make a deal with yourself.',
  INVALID_AMOUNT: 'Enter a valid amount.',
  INVALID_BANK_DEAL: 'Look up the seller’s bank account again.',
};
const refuse = (reason: string | null) => { if (reason) fail(reason, REFUSAL_TEXT[reason] ?? 'This action isn’t allowed right now. Pull to refresh.'); };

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
        // The storage id arrives from the app. Another account's id would hand over that person's file folders
        // (identity selfie, business papers, evidence), so an id already on a profile is refused.
        const holders = await client.models.User.userByIdentityId({ identityId: inputProfile.identityId });
        if (holders.errors?.length) fail('PROFILE_LOOKUP_FAILED');
        if (holders.data.some((u: any) => u.id !== sub)) fail('INVALID_IDENTITY', 'We couldn’t set up your account. Sign out and sign in again.');
        // One confirmed phone and one email per live account, compared in canonical form (Gmail dots and +tags ignored).
        // A number another live account holds is refused, unless Cognito now signs it in to this caller: then it has
        // changed hands (number-recovery.ts) and the profile is made without taking it over yet.
        const contacts = await claimNewProfileContacts(client, sub, inputProfile,
          { phoneMoved: () => numberMovedTo(sub, inputProfile.phoneNumber, new CognitoIdentityProviderClient({})) });
        if ('inUse' in contacts) fail('CONTACT_IN_USE', contacts.inUse === 'PHONE'
          ? 'This phone number is already on another Cleer account. Sign in to that account instead.'
          : 'This email address is already on another Cleer account. Sign in to that account instead.');
        const created = await client.models.User.create({ ...inputProfile, ...(contacts.returning ? { returningContact: true } : {}) });
        profile = created.data;
        // "Create my account" after paying without one: that confirmed number's guest deals move to this account.
        if (profile) await claimGuestDeals(client, sub, inputProfile.phoneNumber, inputProfile.isPhoneVerified === true).catch(e => console.warn('GUEST_CLAIM_FAILED', String(e?.message ?? e).slice(0, 80)));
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
        let patch: Record<string, any> = claims ? contactRefresh(profile, claims) : {};
        if (Object.keys(patch).length) {
          // A newly confirmed phone or email that another live account holds stays off this profile.
          const contacts = await claimRefreshedContacts(client, sub, profile, patch);
          if (contacts.refused.length) console.warn('CONTACT_IN_USE_ON_REFRESH', { sub, refused: contacts.refused });
          patch = { ...contacts.patch, ...(contacts.returning ? { returningContact: true } : {}) };
        }
        // "Codes when abroad" saved before it kept the email: tied now to the email this profile already had.
        if (!('email' in patch) && profile.email && profile.isEmailVerified) await bindAbroadCodesEmail(sub, profile.email).catch(() => undefined);
        if (Object.keys(patch).length) {
          // The Trust Score counts a verified email, so the stored score and its history move with the profile.
          const next = { ...profile, ...patch };
          const before = computeTrust(profile), after = computeTrust(next);
          const updated = await client.models.User.update({ id: sub, ...patch, trustScore: after, level: computeLevel(next) } as any);
          if (!updated.errors?.length && updated.data) {
            const previous = profile;
            profile = updated.data;
            if (patch.isEmailVerified === true) await recordTrustMove(client, sub, before, after, 'Verified your email address');
            // A changed phone or email: the owner's phones get the activity and payouts wait a day. The old number and old
            // email were told when the change was asked for (contact-change.ts). A changed email ends "Codes when abroad".
            const changes = contactChanges(previous, patch);
            // One phone change is all the customer makes: Cleer on WhatsApp and the shop's order number come along.
            const phone = changes.find(c => c.kind === 'PHONE');
            const follow = phone?.to ? await followPhoneChange(client, sub, phone.from, phone.to,
              { wa: process.env.AI_BUDGET_TABLE ? new WaStore() : null, audit: entry => writeAudit(client, entry as any) }) : null;
            await alertContactChange(client, sub, previous, changes, { follow });
            if (changes.some(c => c.kind === 'EMAIL')) await setAbroadCodes(null, sub, false).catch(() => undefined);
          }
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
      // Deals are read a few at a time and each deal's people and payee together. The caches hold the read itself, so
      // a person on several deals is still read once. One after another, 100 deals took several hundred round trips.
      const users = new Map<string, Promise<any>>();
      const name = async (id: string | null | undefined) => {
        if (!id) return null;
        if (!users.has(id)) users.set(id, client.models.User.get({ id }).then((r: any) => { if (r.errors?.length) fail('LOOKUP_FAILED'); return r.data; }));
        const u = await users.get(id); if (!u) return null;
        const first = u.legalFirstName || u.firstName, last = u.legalLastName || u.lastName;
        if (first === 'Pending' && last === 'Verification') return null;
        return `${first || ''} ${last || ''}`.trim() || null;
      };
      // Where the money will be paid, for both sides of the deal: the bank, the name on the account and its last four
      // digits. Only the seller can read their payout account itself, so without this the buyer saw "Paid to" blank.
      // The full number never leaves here. Null while the seller has not added a bank yet.
      const payees = new Map<string, Promise<{ bankName: string; accountName: string; last4: string } | null>>();
      const payee = async (a: any) => {
        const number = a.recipientAccountNumber, code = a.recipientBankCode;
        if (!number || !code || number === 'PENDING') return null;
        const key = `${number}|${code}`;
        if (!payees.has(key)) {
          payees.set(key, client.models.PayoutDestination.get({ accountNumber: number, bankCode: code }).catch(() => ({ data: null }))
            .then(({ data: p }: any) => p ? { bankName: p.bankName, accountName: p.accountName, last4: String(p.accountNumber).slice(-4) } : null));
        }
        return (await payees.get(key)) ?? null;
      };
      const reads = await mapLimit(ids as string[], 10, id => client.models.Agreement.get({ id }));
      // Checked in the order asked, so the answer is the one a loop would give.
      const deals = reads.map(r => {
        if (r.errors?.length) fail('LOOKUP_FAILED');
        const a = r.data;
        if (!a || !isParticipant(a, sub)) fail('NOT_FOUND');
        return a!;
      });
      const result: Record<string, any> = {};
      await mapLimit(deals, 10, async (a, i) => {
        const id = (ids as string[])[i];
        const [payeeOf, senderName, recipientName, initiatorName, accountMissing] = await Promise.all([
          payee(a), name(a.senderId), name(a.recipientId), name(a.initiatorId),
          isSeller(a, sub) ? payoutAccountMissing(client, a) : Promise.resolve(false),
        ]);
        result[id] = { senderId: a.senderId, recipientId: a.recipientId, initiatorId: a.initiatorId,
          payee: payeeOf,
          senderName, recipientName, initiatorName,
          chatAccepted: chatAccepted(a), canSendChat: canSendChat(a),
          // What the app needs to show the same fee figures the server charges.
          feeBearer: a.feeBearer ?? 'SENDER', feeWaived: waiverStands(a), deliveryFee: (a as any).deliveryFee ?? null, shopOrder: !!a.storefrontListingId && !a.serviceKind,
          // The buyer can add a courier price before paying; the seller can offer one on a one-off sale of goods.
          courierAvailable: !a.serviceKind && (!!a.storefrontListingId || !!(a as any).deliveryPickup),
          canOfferCourier: (a.initiatorRole === 'RECIPIENT' ? a.initiatorId : a.recipientId) === sub && !courierOfferRefusal(a),
          // Where the goods are going, so the deal page asks for the right kind of address (Nigeria or abroad).
          goodsDestination: a.goodsDestination ?? null,
          courierOffered: !!(a as any).deliveryPickup,
          // Once the seller has accepted a deal with courier delivery, the buyer can only take it out if the seller
          // changed the price afterwards (the same rule delivery-action applies).
          courierRemovable: buyerMayDeclineDelivery(a),
          shipmentBooked: !!a.activeShipmentId,
          // A seller's deposit or staged job: the dated terms both sides agreed (shared/order-terms.ts).
          orderTerms: (() => { const t = (a as any).orderTerms; if (t == null) return null; try { return typeof t === 'string' ? JSON.parse(t) : t; } catch { return null; } })(),
          // The new order of things for a person-to-person sale: the buyer's address (hidden from the seller), the
          // seller's choice of delivery, then the buyer reviews the total and pays.
          deliveryChoice: (a as any).deliveryChoice ?? null, deliveryArea: (a as any).deliveryDropoffArea ?? null,
          hasDeliveryAddress: !!(a as any).deliveryDropoff,
          needsDeliveryAddress: a.senderId === sub && !a.storefrontListingId && !a.paymentLinkId && String(a.category ?? '').toLowerCase() === 'physical_goods' && a.disbursementType === 'ONE_TIME'
            && ['AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(a.status ?? '') && !(a as any).deliveryDropoff && (!!(a as any).deliveryPickup || a.goodsDestination === 'shippedAbroad'),
          // The seller's payout is held because the account name doesn't match their verified name: they can move it.
          payoutNameHold: isSeller(a, sub) && !!(a as any).payoutHold && (a as any).payoutHoldReason === 'NAME_MISMATCH',
          // The deal's payout account was removed: the seller picks another one the same way.
          payoutAccountMissing: accountMissing,
          sellerMustChooseDelivery: !!(a as any).deliveryDropoff && !(a as any).deliveryChoice && !a.storefrontListingId && !a.paymentLinkId && ['AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(a.status ?? ''),
          deliveryChoiceSummary: deliverySummary(a),
          // The buyer's courier price was worked out for a parcel they guessed: the seller still has to confirm it.
          parcelToConfirmKg: a.recipientId === sub && a.status === 'AWAITING_FUNDING' && (a as any).deliveryFeeState === 'QUOTED' && (a as any).deliveryParcelConfirmed === false
            ? (() => { try { return JSON.parse((a as any).deliveryParcel)?.weightKg ?? null; } catch { return null; } })() : null };
      });
      // Keys in the order asked.
      return JSON.stringify(Object.fromEntries((ids as string[]).map(id => [id, result[id]])));
    }
    case 'splitPayoutDetails':
    case 'saveSplitPayee':
    case 'removeSplitPayee':
      return JSON.stringify(await sellerSplitPayout(client, sub, input, event.arguments.action, s => requireReleaseApproval(client, s, input, { pepper: pinPepper(process.env), strict: pinEnforced(process.env) })));
    case 'confirmIdentity':
      // Asked by a phone set to "ask again before money moves" when it has no fingerprint or face to check.
      return JSON.stringify(await confirmIdentity(sub, input));
    case 'submitRating':
      // A rating sent from WhatsApp ("RATE 5"): the app's own rule (shared/deal-rating.ts).
      return JSON.stringify(await submitDealRating(client, sub, input, new Date().toISOString()));
    // A phone's IMEI or a car's VIN on the deal (shared/item-identity.ts): read by either side, set by the seller
    // before payment, checked by the buyer after.
    case 'itemIdentity':
      return JSON.stringify(await readItemIdentity(client, sub, input));
    case 'setItemIdentity':
      return JSON.stringify(await setItemIdentity(client, sub, input, new Date().toISOString()));
    case 'answerItemIdentity':
      return JSON.stringify(await answerItemIdentity(client, sub, input, new Date().toISOString()));
    case 'confirmWithPin':
      // The Cleer PIN (or, for an account with no PIN yet, its password) checked on its own, with the PIN's own lock.
      // Asked before a second bank account is added from WhatsApp (shared/wa-bot/bank-page.ts).
      await refuseWhileLocked(sub);
      await requireReleaseApproval(client, sub, input, { pepper: pinPepper(process.env), strict: pinEnforced(process.env) });
      return JSON.stringify({ ok: true });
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
      // An account locked after a bank change from a brand-new phone releases nothing until it is unlocked.
      await refuseWhileLocked(sub);
      // Reauthentication is bound to the caller and this operation; a local biometric flag cannot bypass it.
      await requireReleaseApproval(client, sub, input, { pepper: pinPepper(process.env), strict: pinEnforced(process.env) });
      // Released soon after a forgotten password was replaced: the money waits out the rest of that day first.
      // Delivered with the buyer's handover code: the money goes at once. A release soon after a password reset still waits.
      const codeUsed = !input.milestoneId && agreement.disbursementType !== 'MILESTONES' && await handoverCodeConfirmed(client, agreement);
      const floorMs = releaseWaitMs(codeUsed);
      const coolOffMs = releaseCoolOffMs(now, await passwordResetAtMs(sub), { release: { coolOffMs: floorMs }, security: RULES.security });
      if (input.milestoneId) {
        const { data: milestone } = await client.models.Milestone.get({ id: input.milestoneId });
        if (!milestone || milestone.agreementId !== agreement.id) fail('NOT_FOUND');
        // The buyer approved the stage shown on their sheet. If the deal has moved on since, refuse rather than release a stage they did not see.
        if (agreement.activeMilestoneId !== milestone.id) fail('CHANGED', 'This stage has already moved on. Open the deal again and check the amount before you release it.');
        refuse(checkMilestoneUpdate({ id: milestone.id, status: to }, milestone as any, agreement as any, sub));
        const result: any = await client.graphql({ query: `mutation ReleaseMilestone($input: UpdateMilestoneInput!, $condition: ModelMilestoneConditionInput) { updateMilestone(input: $input, condition: $condition) { id } }`, variables: {
          input: { id: milestone.id, status: to, lastUpdatedBy: sub, ...milestonePatch({ status: to }, milestone as any, now, coolOffMs) }, condition: { status: { eq: milestone.status } },
        } });
        if (result.errors?.length) fail('CHANGED', 'This milestone changed. Refresh and try again.');
        return JSON.stringify({ id: milestone.id });
      }
      if (agreement.disbursementType === 'MILESTONES') fail('MILESTONE_REQUIRED');
      if (!(await moveAgreement(client, agreement, to, agreementPatch(change, agreement as any, now, coolOffMs, floorMs), sub))) fail('CHANGED');
      return JSON.stringify({ id: agreement.id });
    }
    // "What arrived?": the buyer accepts some of the items at the door (shared/door-outcome.ts). The same PIN or
    // password as a full release; the payout waits the full release pause, so the seller sees the split first.
    case 'acceptPart': {
      await refuseWhileLocked(sub);
      return JSON.stringify(await acceptPart(client, sub, input, {
        approve: (s, i) => requireReleaseApproval(client, s, i, { pepper: pinPepper(process.env), strict: pinEnforced(process.env) }),
        releaseAt: async (s) => {
          const floorMs = releaseWaitMs(false);
          const coolOffMs = releaseCoolOffMs(now, await passwordResetAtMs(s), { release: { coolOffMs: floorMs }, security: RULES.security });
          return new Date(now + Math.max(coolOffMs, floorMs)).toISOString();
        },
        refusal: (a, shipment) => refusalFor({ action: 'acceptPart', role: 'BUYER', actor: sub, agreement: a, shipment }),
        moveShipment: async (s) => { await moveShipment(client, s, 'CONFIRMED', { confirmedAt: new Date(now).toISOString(), ...(s.deliveredAt ? {} : { deliveredAt: new Date(now).toISOString() }) }); },
        event: async (s, note) => { await appendDeliveryEvent(client, s, { type: 'BUYER_CONFIRMED', source: 'BUYER_APP', actorId: sub, note }); },
        tell: async (userId, heading, body, a, key) => { await createActivityRecord(client, userId, 'PAYMENT', heading, body, a.id, undefined, a.description, key); },
        naira: (n) => plainMoney(n, 'NGN'),
      }));
    }
    case 'updateAgreement': return applyAgreementUpdate(input, sub, now);
    case 'createAgreement': {
      // One round trip for create → draft options → milestones → publish. Every step runs the same rule as the
      // separate calls (checkStatic for create and milestones, applyAgreementUpdate for publishing).
      // The app sends one id per attempt at a form. A retry after a lost reply gets the first agreement back, never a second one.
      const requestId = typeof input.requestId === 'string' && /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(input.requestId) ? input.requestId.toLowerCase() : undefined;
      const alreadyCreated = async () => {
        if (!requestId) return null;
        const { data: prior } = await client.models.Agreement.get({ id: requestId });
        if (!prior) return null;
        if (prior.initiatorId !== sub) fail('CREATE_FAILED', 'We couldn’t create this agreement. Please try again.');
        if (prior.status === 'DRAFT') {
          if (now - Date.parse(prior.createdAt ?? '') < 2 * 60 * 1000) fail('CREATE_IN_PROGRESS', 'This agreement is still being created. Wait a moment, then check your agreements before trying again.');
          // Never create again under this id while the abandoned draft or any of its stages is still stored:
          // the stages would attach to the new agreement next to the new ones.
          if (!(await discardUnpublishedDraft(requestId))) fail('CREATE_FAILED', 'We couldn’t finish creating this agreement. Please try again.');
          return null;
        }
        // Only a retry gets the first answer back: the agreement must be new and still waiting, as a fresh create would be.
        const recent = now - Date.parse(prior.createdAt ?? '') < REPEAT_CREATE_WINDOW_MS;
        if (!recent || !['AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(prior.status as string)) fail('ALREADY_CREATED', 'This agreement has already been created. You’ll find it in your agreements.');
        return JSON.stringify({ id: prior.id, shortCode: prior.shortCode, status: prior.status });
      };
      const repeated = await alreadyCreated();
      if (repeated) return repeated;
      const built = buildDraft(input.agreement ?? {}, input.milestones, sub, now);
      if ('refusal' in built) refuse(built.refusal);
      const { draft, milestones, publishTo } = built as Exclude<typeof built, { refusal: string }>;
      // The creator learns now if the deal is over their limit, not after days of waiting at the pay step. Only the
      // item price counts (delivery passes through to the courier).
      await assertWithinLimit(client, sub, Number(draft.amount));
      if (draft.initiatorRole === 'RECIPIENT') {
        // A seller can only be paid into an account they own.
        const { data: payout } = await client.models.PayoutDestination.get({ accountNumber: draft.recipientAccountNumber, bankCode: draft.recipientBankCode });
        if (!payout || payout.userId !== sub) fail('PAYOUT_NOT_YOURS', 'Choose one of your own payout accounts.');
      }
      if (draft.payoutLocked) {
        // The name the buyer reviewed must be the bank's name for this exact account, never just what the app sent.
        const bankName = await token().then(t => resolveAccountName(draft.recipientAccountNumber, draft.recipientBankCode, t, env.AMPLIFY_DATA_BUSINESS_ENV!))
          .catch(() => fail('ACCOUNT_LOOKUP_FAILED', 'We couldn’t confirm the name on this account. Check the account number and bank, then try again.'));
        if (!sameAccountName(bankName, draft.expectedRecipientName)) fail('ACCOUNT_NAME_CHANGED', 'The account name doesn’t match this account number. Look up the account again before you continue.');
        draft.expectedRecipientName = bankName.trim().slice(0, 120);
      }
      let shortCode = typeof input.agreement?.shortCode === 'string' && /^[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$/.test(input.agreement.shortCode) ? input.agreement.shortCode : newShortCode();
      for (let i = 0; ; i++) {
        const { data: taken } = await client.models.Agreement.listAgreementByShortCode({ shortCode }, { limit: 1 });
        if (!taken?.length) break;
        if (i >= 4) fail('CODE_UNAVAILABLE', 'Please try again.');
        shortCode = newShortCode();
      }
      // Pay again: the deal goes to the seller of a deal the buyer finished cleanly, at the number Cleer holds for
      // them. The app never had that number, so any number it sent is replaced (shared/pay-again.ts).
      const repeatOf = input.options?.repeatOf;
      if (repeatOf != null && (draft.initiatorRole !== 'SENDER' || draft.payoutLocked)) fail('REPEAT_NOT_ALLOWED', 'Start a new deal with their number.');
      const repeatPhone = repeatOf != null ? await repeatInvite(client, sub, repeatOf) : undefined;
      // Bank-account deals expire 48 hours after they are published if nobody accepts them.
      const create = { ...draft, shortCode, ...agreementOptionsPatch({ ...(input.options ?? {}), ...(repeatPhone ? { invitedPhone: repeatPhone } : {}) }), ...(draft.payoutLocked ? { acceptBy: new Date(now + BANK_DEAL_ACCEPT_MS).toISOString() } : {}) };
      refuse(checkStatic('createAgreement', { input: create }, sub));
      // A seller's deposit or staged job: the terms are kept only if they match the stages (shared/order-terms.ts).
      let terms: { orderTerms?: string } = {};
      if (input.options?.orderTerms != null) {
        const { data: me } = await client.models.User.get({ id: sub });
        const checked = orderTermsAtCreate(input.options.orderTerms, draft as any, milestones as any, new Date(now + 3_600_000).toISOString().slice(0, 10), (me as any)?.trustScore);
        if ('refusal' in checked) refuse(checked.refusal);
        terms = checked as { orderTerms?: string };
      }
      const created = await client.models.Agreement.create({ ...(requestId ? { id: requestId } : {}), ...create, ...terms, ...(await courierAtCreate(create, input.options ?? {}, sub)) } as any);
      if (created.errors?.length || !created.data) {
        const raced = await alreadyCreated();
        if (raced) return raced;
        console.error('CREATE_AGREEMENT_FAILED', JSON.stringify(created.errors ?? []).slice(0, 2000));
        fail('CREATE_FAILED', 'We couldn’t create this agreement. Please try again.');
      }
      const id = created.data!.id;
      const writtenMilestones: string[] = [];
      const writtenRows: any[] = [];
      try {
        // Check every milestone before writing any, so a refused one leaves nothing behind.
        const inputs = milestones.map(m => ({ ...m, agreementId: id, status: 'PENDING' }));
        for (const mInput of inputs) refuse(checkStatic('createMilestone', { input: mInput }, sub));
        const results = await Promise.all(inputs.map(async (mInput) => {
          const r = await client.models.Milestone.create(milestoneCreateInput(mInput, draft.participants) as any);
          if (r.data?.id) { writtenMilestones.push(r.data.id); writtenRows.push(r.data); }
          return !r.errors?.length && !!r.data;
        }));
        // Never publish a milestone deal with missing milestones.
        if (results.some(ok => !ok)) fail('CREATE_FAILED', 'We couldn’t save the milestones. Please try again.');
        // The rows just written are passed in: a fresh row can be missing from a scan straight after it is written.
        await applyAgreementUpdate({ id, status: publishTo }, sub, now, writtenRows);
      } catch (error) {
        await discardUnpublishedDraft(id, writtenMilestones);
        throw error;
      }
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
    // Stages are written only with their deal, in createAgreement, which checks they add up to the total. A stage
    // added on its own could be slipped onto a draft while createAgreement publishes it (the app picks the deal's id).
    case 'createMilestone': return fail('NOT_ALLOWED', 'Stages are set when the agreement is created.');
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
      if (typeof input.flutterwaveId !== 'string' || !/^[A-Za-z0-9_-]{1,150}$/.test(input.flutterwaveId)) fail('INVALID_PAYMENT');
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
      if (ownerFolderOf(key) !== me?.identityId && !(await partyUploadForDeal(client, key, sub))) {
        // A file not in the caller's folder and not named for one of their deals is found by reading through the
        // evidence and delivery tables, which is slow. Limited per account so made-up names can't be used to tie the
        // tables up (penetration test F2, 22 Dec 2026).
        if (!(await withinRateLimit('proofLookup', sub, PROOF_LOOKUPS_PER_HOUR, 3600))) fail('RATE_LIMITED', 'Too many files opened. Try again in a while.');
        const agreementId = await agreementForKey(client, key);
        const { data: a } = agreementId ? await client.models.Agreement.get({ id: agreementId }) : { data: null };
        if (!a || !isParticipant(a, sub)) fail('NOT_FOUND');
      }
      const url = await getSignedUrl(new S3Client({}), new GetObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key }), { expiresIn: 300 });
      return JSON.stringify({ id: key, url });
    }
    // The name rule payouts use, run when a seller adds a bank account: they learn now, not after delivering, that an
    // account won't be paid. The bank's own name is looked up here; what the app shows is never trusted.
    case 'checkPayoutAccount': {
      const accountNumber = String(input.accountNumber ?? ''), bankCode = String(input.bankCode ?? '');
      if (!/^\d{10}$/.test(accountNumber) || !/^[A-Za-z0-9]{2,10}$/.test(bankCode)) fail('INVALID_REQUEST', 'Enter a 10-digit account number and choose the bank.');
      if (!await withinRateLimit('payout-name-check', sub, 20, 86_400)) fail('RATE_LIMITED', 'Too many account checks today. Try again tomorrow.');
      const bankName = await token().then(t => resolveAccountName(accountNumber, bankCode, t, env.AMPLIFY_DATA_BUSINESS_ENV!))
        .catch(() => fail('ACCOUNT_LOOKUP_FAILED', 'We couldn’t confirm the name on this account. Check the account number and bank, then try again.'));
      const { data: me } = await client.models.User.get({ id: sub });
      // The sandbox bank answers one fixed name for every account: there, the caller's own verified name stands in.
      const v = payoutNameVerdict(me, bankNameToCheck(bankName, payoutNameVerdict(me, '').expected));
      // The bank's name is returned only when it is the caller's own: a stranger's name is never shown.
      return JSON.stringify({ ok: v.ok, bankName: v.ok ? bankName : null, expected: v.expected });
    }
    // Saving a payout account. The bank's own name is looked up again here and must be the caller's verified name. An
    // account another Cleer account already holds can pass to the caller when the bank says it is theirs and not the
    // holder's (shared/payout-reclaim.ts), so nobody can block the real owner by saving their number first.
    case 'addPayoutAccount': {
      const accountNumber = String(input.accountNumber ?? ''), bankCode = String(input.bankCode ?? '');
      if (!/^\d{10}$/.test(accountNumber) || !/^[A-Za-z0-9]{2,10}$/.test(bankCode)) fail('INVALID_REQUEST', 'Enter a 10-digit account number and choose the bank.');
      const view = (d: any) => JSON.stringify({ accountNumber: d.accountNumber, bankCode: d.bankCode, bankName: d.bankName, accountName: d.accountName, currency: d.currency ?? 'NGN', createdAt: d.createdAt ?? null });
      const found = await client.models.PayoutDestination.get({ accountNumber, bankCode });
      if (found.errors?.length) fail('TRY_AGAIN', 'We couldn’t add this account just now. Try again.');
      if (found.data?.userId === sub) return view(found.data);
      // Edge-ID-Takeover: the app asks this first to show the lock or the ID check, and the server asks it again here,
      // so a new bank is never added from a new phone or while the account is locked, whatever the app does.
      await enforceBankChange(client, sub, callerDeviceKey(event));
      if (!await withinRateLimit('payout-name-check', sub, 20, 86_400)) fail('RATE_LIMITED', 'Too many account checks today. Try again tomorrow.');
      const resolved = await token().then(t => resolveAccountName(accountNumber, bankCode, t, env.AMPLIFY_DATA_BUSINESS_ENV!))
        .catch(() => fail('ACCOUNT_LOOKUP_FAILED', 'We couldn’t confirm the name on this account. Check the account number and bank, then try again.'));
      const { data: me } = await client.models.User.get({ id: sub });
      // The sandbox bank answers one fixed name for every account: there, the caller's own verified name stands in.
      const name = bankNameToCheck(resolved, payoutNameVerdict(me, '').expected).trim().slice(0, 120);
      const v = payoutNameVerdict(me, name);
      if (!v.ok) fail('PAYOUT_NAME_MISMATCH', `This bank account isn’t in your verified name (${v.expected}). Add an account in your own name.`);
      const bankLabel = typeof input.bankName === 'string' && input.bankName.trim() ? input.bankName.trim().slice(0, 100) : bankCode;
      const row = { accountNumber, bankCode, currency: 'NGN', userId: sub, bankName: bankLabel, accountName: name };
      let held = found.data;
      if (!held) {
        const made = await client.models.PayoutDestination.create(row);
        if (!made.errors?.length && made.data) return view(made.data);
        // Saved by someone else a moment ago: read who has it now.
        held = (await client.models.PayoutDestination.get({ accountNumber, bankCode })).data;
        if (!held) fail('TRY_AGAIN', 'We couldn’t add this account just now. Try again.');
        if (held.userId === sub) return view(held);
      }
      return view(await reclaimPayoutAccount(client, me, held, row, name));
    }
    // The seller moves this deal's payout to another of their own saved accounts, up to the moment it is sent. An
    // account that passes the name rule also lifts a name-mismatch hold, so the seller needn't wait for staff.
    case 'useAnotherPayoutAccount': {
      const { data: a } = await client.models.Agreement.get({ id: String(input.agreementId ?? '') });
      if (!a || !isSeller(a, sub)) fail('NOT_FOUND');
      // Where money is paid can't change while the account is locked after a suspected takeover, and needs the same
      // PIN (or password) as a release: a stolen sign-in could otherwise send a deal's money to another saved account.
      await refuseWhileLocked(sub);
      await requireReleaseApproval(client, sub, input, { pepper: pinPepper(process.env), strict: pinEnforced(process.env) });
      const d = await ownPayoutAccount(sub, input.accountNumber, input.bankCode);
      const holdLifted = await moveDealPayout(a, d, sub);
      return JSON.stringify({ ok: true, holdLifted });
    }
    // Which saved account sales from the seller's links, shop and pay code are paid into.
    case 'mainPayoutAccount': {
      const d = await sellerPayoutDestination(client, sub);
      return JSON.stringify(d ? { accountNumber: d.accountNumber, bankCode: d.bankCode } : {});
    }
    // The seller chooses that account. It must be their own and in their verified name, like any payout.
    case 'setMainPayoutAccount': {
      // Where money is paid can't change while the account is locked after a suspected takeover.
      await refuseWhileLocked(sub);
      const d = await ownPayoutAccount(sub, input.accountNumber, input.bankCode);
      const choice = { id: sub, userId: sub, accountNumber: d.accountNumber, bankCode: d.bankCode, chosenAt: new Date().toISOString() };
      const { data: before } = await client.models.MainPayout.get({ id: sub });
      const { errors } = before ? await client.models.MainPayout.update(choice) : await client.models.MainPayout.create(choice);
      if (errors?.length) fail('TRY_AGAIN', 'We couldn’t change your main bank just now. Try again.');
      return JSON.stringify({ ok: true, accountNumber: d.accountNumber, bankCode: d.bankCode });
    }
    // Removing a saved payout account. Refused while a deal not yet paid out still pays to it, so no payout is left
    // with nowhere to go. With moveTo (another of the seller's own accounts) those deals are moved first, then it goes.
    case 'removePayoutAccount': {
      const accountNumber = String(input.accountNumber ?? ''), bankCode = String(input.bankCode ?? '');
      const { data: d } = await client.models.PayoutDestination.get({ accountNumber, bankCode });
      if (!d || d.userId !== sub) fail('NOT_FOUND');
      let open = await openDealsOnAccount(client, sub, accountNumber, bankCode);
      if (open.count > 0 && input.moveToAccountNumber != null) {
        if (String(input.moveToAccountNumber) === accountNumber && String(input.moveToBankCode ?? '') === bankCode) fail('INVALID_REQUEST', 'Choose a different account to move these deals to.');
        // Moving these deals' money to another account: the same lock and PIN as useAnotherPayoutAccount.
        await refuseWhileLocked(sub);
        await requireReleaseApproval(client, sub, input, { pepper: pinPepper(process.env), strict: pinEnforced(process.env) });
        const to = await ownPayoutAccount(sub, input.moveToAccountNumber, input.moveToBankCode);
        // A deal whose payout is already on its way can't move: it stays counted below and the account is kept.
        for (const deal of open.deals) await moveDealPayout(deal, to, sub).catch(() => false);
        open = await openDealsOnAccount(client, sub, accountNumber, bankCode);
      }
      if (open.count > 0) return JSON.stringify({ removed: false, reason: 'ACCOUNT_IN_USE', openDeals: open.count, amount: open.amount, currency: open.currency });
      // Remember that this person has had a bank account before it goes: the next one they add is a changed bank (a
      // day's wait), not a new seller's first (shared/new-bank-hold.ts). If that cannot be saved, the account stays.
      await claimFirstBank(sub, d!).catch(() => fail('TRY_AGAIN', 'We couldn’t remove this account just now. Please try again.'));
      const { errors } = await client.models.PayoutDestination.delete({ accountNumber, bankCode });
      if (errors?.length) fail('DELETE_FAILED');
      return JSON.stringify({ removed: true, accountNumber, bankCode });
    }
    case 'startHostedCheckout': {
      if (!hostedCardsEnabled()) fail('PAYMENT_METHOD_UNAVAILABLE', 'Please choose bank transfer or USSD.');
      const redirect = new URL(String(input.redirectUrl));
      const hosts = (process.env.CHECKOUT_REDIRECT_HOSTS ?? '').split(',').map((h) => h.trim());
      if (redirect.protocol !== 'https:' || !hosts.includes(redirect.host)) fail('INVALID_REDIRECT', 'This payment page isn’t allowed.');
      // A card from outside Nigeria costs more to take. The buyer chose it, so the buyer pays the whole difference.
      const foreignCard = input.foreignCard === true;
      if (foreignCard && !paymentCapabilities().internationalCardEnabled) fail('PAYMENT_METHOD_UNAVAILABLE', 'Foreign cards aren’t available yet. Choose bank transfer.');
      const { agreement, me, amount, gatewayFee } = await cardCheckoutTotal(input, sub, foreignCard);
      const checkout = await lockedHostedCheckout(client,sub,{amount,currency:agreement.currency,redirectUrl:redirect.toString(),agreementId:agreement.id,
        customer:{email:me.email??`no-email+${sub}@${process.env.CHECKOUT_NO_EMAIL_DOMAIN}`,name:`${me.firstName} ${me.lastName}`,phone:me.phoneNumber}},gatewayFee);
      // "Save this card for next time": kept with the payment reference. The card is saved only once Flutterwave has
      // verified the payment (shared/saved-cards.ts); a failure to note the choice never stops the payment.
      await rememberSaveChoice(sub, agreement.id, checkout.reference, input.saveCard === true && !foreignCard).catch(() => undefined);
      return JSON.stringify(checkout);
    }
    // Saved cards (shared/saved-cards.ts): the buyer's cards (brand, last four, expiry only) and whether they may be used now.
    case 'listSavedCards':
      return JSON.stringify(await savedCardsOffer(client, sub, callerDeviceKey(event)));
    case 'deleteSavedCard':
      return JSON.stringify(await deleteSavedCard(client, sub, input.cardId));
    // Pays the deal with a saved card. The total is worked out here exactly as for the hosted page; only the verify
    // path marks it paid. DECLINED / NEEDS_AUTH tell the app to offer a new card.
    case 'payWithSavedCard': {
      if (!hostedCardsEnabled()) fail('PAYMENT_METHOD_UNAVAILABLE', 'Please choose bank transfer or USSD.');
      const { agreement, amount, gatewayFee } = await cardCheckoutTotal(input, sub, false);
      const result = await payWithSavedCard(client, sub, callerDeviceKey(event), { agreement, amount, gatewayFee, cardId: input.cardId }, {
        settle: async (txId) => { await refreshCollection(client, txId, await token(), env.AMPLIFY_DATA_BUSINESS_ENV!); },
      });
      return JSON.stringify(result);
    }
    default:
      return fail('UNKNOWN_ACTION');
  }
};

/**
 * The card total for a deal the caller is about to pay, the same for the hosted page and a saved card: the deal must
 * be the caller's to pay, a retired fee waiver comes off first, and the total they reviewed must still be the total.
 */
async function cardCheckoutTotal(input: any, sub: string, foreignCard: boolean) {
  const { data: a } = await client.models.Agreement.get({ id: input.agreementId });
  await assertPayable(client, a, sub);
  if (!isBuyer(a!, sub)) fail('FORBIDDEN', 'Only the buyer pays.');
  // A waiver left on an unpaid deal by a retired fee-free promo comes off before the card is charged.
  const agreement = await settleFeeOffer(client, a!).catch(() => fail('TRY_AGAIN', 'We could not check this payment just now. Try again.'));
  const { data: me } = await client.models.User.get({ id: sub });
  if (!me) fail('NOT_FOUND');
  const shares = feeShares(agreement.amount, agreement.feeBearer, agreement.feeWaived);
  const cardExtra = foreignCard ? foreignCardExtra(agreement.amount) : 0;
  const amount = Math.round((agreement.amount + shares.buyer + cardExtra) * 100) / 100;
  // The total the buyer reviewed must be the one charged: a delivery price changed meanwhile sends them back to review.
  if (input.expectedTotal != null && Math.round(Number(input.expectedTotal) * 100) !== Math.round(amount * 100)) {
    fail('PRICE_CHANGED', 'The total changed since you opened this. Check the new total before paying.');
  }
  return { agreement, me: me!, amount, gatewayFee: Math.round((gatewayFeeFor(agreement.amount) + cardExtra) * 100) / 100 };
}

/** How long a repeated createAgreement request gets the first agreement back instead of a refusal. */
/** One of the caller's own saved payout accounts that passes the payout name rule, or a refusal. */
async function ownPayoutAccount(sub: string, accountNumber: unknown, bankCode: unknown): Promise<any> {
  const { data: d } = await client.models.PayoutDestination.get({ accountNumber: String(accountNumber ?? ''), bankCode: String(bankCode ?? '') });
  if (!d || d.userId !== sub) fail('PAYOUT_NOT_YOURS', 'Choose one of your own payout accounts.');
  const { data: me } = await client.models.User.get({ id: sub });
  const v = payoutNameVerdict(me, destinationName(d), (d as any).nameAcceptedName);
  if (!v.ok) fail('PAYOUT_NAME_MISMATCH', `This bank account isn’t in your verified name (${v.expected}). Choose an account in your own name.`);
  return d;
}

/**
 * The seller moves a deal's payout to another of their own saved accounts, up to the moment it is sent. An account that
 * passes the name rule also lifts a name-mismatch hold, and a hold because the deal's account was removed: the seller
 * needn't wait for staff. Returns whether a hold was lifted.
 */
async function moveDealPayout(a: any, d: any, sub: string): Promise<boolean> {
  if (['RELEASED', 'CANCELLED', 'REJECTED'].includes(a.status ?? '') || a.payoutLocked) fail('TOO_LATE', 'The payout account for this deal can’t be changed now.');
  const payouts = await listAll<any>(nextToken => client.models.Payout.payoutsByAgreement({ agreementId: a.id }, { nextToken }));
  // A milestone already paid doesn't stop later milestones being paid to another account.
  if (payouts.some(p => p.status === 'PENDING' || (p.status === 'SUCCESSFUL' && !p.milestoneId))) fail('TOO_LATE', 'The payout has already been sent.');
  // Also when the bank kept refusing the old account and the automatic tries are used up (shared/seller-cash.ts).
  const triesUsedUp = a.payoutHoldReason === 'PAYOUT_FAILED' && payoutFailure(payouts.filter(p => p.agreementId === a.id), a, Date.now()).waitingForYou;
  const liftHold = !!a.payoutHold && (a.payoutHoldReason === 'NAME_MISMATCH' || triesUsedUp || await payoutAccountMissing(client, a));
  const moved = await client.models.Agreement.update({ id: a.id, recipientAccountNumber: d.accountNumber, recipientBankCode: d.bankCode,
    ...(liftHold ? { payoutHold: false, payoutHoldReason: null, payoutAttemptsBase: await failedPayoutCount(client, a.id) } : {}), lastUpdatedBy: sub } as any);
  // The data client reports a refused save in `errors` instead of throwing: without this the seller is told it moved.
  if (moved.errors?.length || !moved.data) fail('PAYOUT_MOVE_FAILED', 'We couldn’t move this payout to the new account. Try again.');
  return liftHold;
}

const REPEAT_CREATE_WINDOW_MS = 15 * 60 * 1000;

/**
 * A createAgreement call that failed part-way must not leave a draft behind.
 * Only while the agreement is still an unpublished DRAFT (a failure after publishing keeps it).
 * The app may create again under the same id, so the draft row is removed last and only once none of its
 * milestones is left: no agreement row means no leftover stages. Returns true when nothing is left.
 * `written` are milestone ids this call just created, deleted by key because a fresh row can be missing from a scan.
 */
async function discardUnpublishedDraft(id: string, written: string[] = []): Promise<boolean> {
  try {
    const { data: current, errors } = await client.models.Agreement.get({ id });
    if (errors?.length) return false;
    if (!current) return true;
    if (current.status !== 'DRAFT') return false;
    const stored = async () => (await milestonesOf<any>(client, id)).map(m => m.id as string);
    const doomed = [...new Set([...written, ...(await stored())])];
    const deleted = await Promise.all(doomed.map(milestoneId => client.models.Milestone.delete({ id: milestoneId })));
    // A delete that answered without an error is done; the index can still show it for a moment, so only a stage
    // that wasn't among the deleted ones (one added meanwhile) stops the cleanup.
    if (deleted.some(r => r.errors?.length) || (await stored()).some(m => !doomed.includes(m))) {
      console.warn('DRAFT_CLEANUP_INCOMPLETE', id);
      return false;
    }
    const removed: any = await (client as any).graphql({
      query: 'mutation DiscardDraft($input: DeleteAgreementInput!, $condition: ModelAgreementConditionInput) { deleteAgreement(input: $input, condition: $condition) { id } }',
      variables: { input: { id }, condition: { status: { eq: 'DRAFT' } } },
    });
    return !removed?.errors?.length;
  } catch (error) {
    console.warn('DRAFT_CLEANUP_FAILED', id, (error as Error).name);
    return false;
  }
}

/** Every agreement change from the app, including publishing a new draft, goes through these checks. */
async function applyAgreementUpdate(input: any, sub: string, now: number, stages?: any[]): Promise<string> {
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
  // Publishing: the stages must be the whole deal, with nobody on them who is not on the deal.
  if (a.status === 'DRAFT' && ['AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(to)) {
    refuse(stagesRefusal(a, stages ?? await milestonesOf<any>(client, a.id)));
  }
  if (needsVerifiedFunding(a.status, to)) {
    const funding = await verifyAgreementFunding(a, createFundingDeps(client, await token(), env.AMPLIFY_DATA_BUSINESS_ENV!));
    if (!funding.ok) fail('PAYMENT_NOT_CONFIRMED', 'We haven’t received confirmation of this payment yet.');
  }
  const patch = agreementPatch(input, a, now);
  // A seller marking a one-time service complete starts the buyer's review window, so a silent buyer can't leave
  // the seller unpaid forever. Physical goods only release on delivery proof or the buyer's own release.
  const physical = a.category === 'physical_goods' || a.category === 'PHYSICAL_GOODS' || !!a.activeShipmentId;
  if (to === 'READY_FOR_RELEASE' && a.status === 'IN_PROGRESS' && isSeller(a, sub) && !physical && a.disbursementType !== 'MILESTONES') {
    // The same check time a delivery gets, including the shorter one a Gold seller has earned.
    const { data: sellerRow } = await client.models.User.get({ id: sub });
    const windowMs = inspectionWindowMs({ isPerishable: !!a.isPerishable, abroad: a.goodsDestination === 'shippedAbroad', sellerLevel: (sellerRow as any)?.level ?? null });
    Object.assign(patch, { releaseEligibleAt: new Date(now + windowMs).toISOString(), inspectionWindowSec: Math.round(windowMs / 1000), remindersSent: [] });
  }
  const moved = await moveAgreement(client, a, to, patch, sub);
  if (!moved) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
  if (a.status === 'DRAFT' && to !== 'DRAFT') await notifyInvitee(client, a, sub);
  return JSON.stringify({ id: a.id });
}

/**
 * Courier details set in the same write that creates a deal (server-written fields, so they are added after the
 * client's own input has been checked).
 *  - A seller asking to be paid can say where a courier collects from and how heavy the parcel is.
 *  - A buyer sending funds can put on a courier price they were shown, worked out from the saved pickup address of
 *    the person they are paying. That person confirms the parcel when they accept.
 */
/** What the buyer is shown about the chosen delivery when reviewing before paying. No addresses. */
function deliverySummary(a: any) {
  // Delivering it themselves, with or without a fee for their own rider (paid by the buyer).
  if (a.deliveryChoice === 'SELF') return { kind: 'SELF', fee: Number(a.deliveryFee) > 0 ? Number(a.deliveryFee) : null };
  let q: any = null;
  try { q = typeof a.deliveryQuote === 'string' ? JSON.parse(a.deliveryQuote) : a.deliveryQuote; } catch { /* none */ }
  if (!q?.provider) return null;
  const manual = String(q.provider).startsWith('manual:');
  return { kind: 'COURIER', courier: manual ? q.service : courierName({ method: 'COURIER', provider: q.provider, providerRef: 'quote' }) ?? 'Courier', service: q.service ?? null,
    etaHours: q.eta ?? null, enteredBySeller: manual, chosenBy: q.chosenBy ?? 'BUYER', fee: a.deliveryFee ?? null };
}

async function courierAtCreate(create: any, options: any, sub: string): Promise<Record<string, unknown>> {
  const offer = options.courier, token = options.quoteToken, dropoffIn = options.dropoff, self = options.selfDelivery === true;
  const abroad = create.goodsDestination === 'shippedAbroad';
  if (abroad && (create.disbursementType !== 'ONE_TIME' || String(create.category ?? '').toLowerCase() !== 'physical_goods' || create.currency !== 'NGN')) {
    fail('ABROAD_GOODS_ONLY', 'Shipping abroad is for a one-off sale of physical goods.');
  }
  if (abroad && create.initiatorRole !== 'RECIPIENT' && dropoffIn == null) fail('INVALID_ADDRESS', 'Enter the address abroad it is going to.');
  if (offer == null && token == null && dropoffIn == null && !self) return {};
  const goods = String(create.category ?? '').toLowerCase() === 'physical_goods';
  if (create.disbursementType !== 'ONE_TIME' || create.currency !== 'NGN' || !goods) fail('COURIER_NOT_OFFERED', 'Courier delivery is for one-off sales of physical goods.');
  if (create.initiatorRole === 'RECIPIENT') {
    // The seller will bring it themselves: the buyer still gives their address (after paying it is shown to the seller).
    if (self && !abroad) return { deliveryChoice: 'SELF', deliveryParcelConfirmed: true };
    if (offer == null) return {};
    let pickup = offer.useSaved === true ? storedPlace(((await client.models.User.get({ id: sub })).data as any)?.courierPickup) : cleanPickup(offer.pickup);
    if (!pickup) fail('NO_SAVED_PICKUP', 'You have no saved pickup address. Enter one.');
    if (offer.useSaved !== true && offer.saveAsDefault !== false) await client.models.User.update({ id: sub, courierPickup: JSON.stringify(pickup) } as any);
    return { deliveryPickup: JSON.stringify(pickup), deliveryParcel: JSON.stringify(cleanParcel(offer)), deliveryParcelConfirmed: true };
  }
  if (token == null) {
    // The buyer's own address, kept where only they can read it. The seller prices delivery to it when they accept
    // (they see the area only), and the buyer reviews the total before paying.
    const { data: me } = await client.models.User.get({ id: sub });
    const trusted = create.goodsDestination === 'familyOrFriendInNigeria' ? options.trustedPerson?.phone : undefined;
    const dropoff = dropoffPlace(dropoffIn, { abroad, phoneFallback: trusted ?? me?.phoneNumber });
    // Optional: the most the buyer will pay for delivery (at least ₦500; anything less would refuse every courier).
    const max = Math.round(Number(options.maxDeliveryFee) * 100) / 100;
    if (options.maxDeliveryFee != null && !(max >= 500)) fail('INVALID_MAX_DELIVERY', 'Enter at least ₦500 as the most you’ll pay for delivery, or leave it empty.');
    // Kept on the buyer's account so the next deal starts with it (sealed; only they get it back).
    if (!abroad) await client.models.User.update({ id: sub, savedDropoff: sealAddress(env.HANDOVER_CODE_KEY, dropoff) } as any).catch(() => undefined);
    return { deliveryDropoff: sealAddress(env.HANDOVER_CODE_KEY, dropoff), deliveryDropoffArea: dropoffArea(dropoff), ...(options.maxDeliveryFee != null ? { maxDeliveryFee: max } : {}) };
  }
  // The price was worked out for one person: whoever holds the phone number this deal is sent to.
  if (!create.invitedPhone) fail('QUOTE_INVALID', 'Check delivery prices again.');
  const { data: matches } = await client.models.User.userByPhone({ phoneNumber: create.invitedPhone });
  const sellers = (matches ?? []).filter((u: any) => u.isPhoneVerified === true && u.id !== sub && !['FROZEN', 'CLOSED'].includes(u.accountStatus) && storedPlace(u.courierPickup));
  if (sellers.length !== 1) fail('QUOTE_EXPIRED', 'The seller’s pickup address is no longer available. Check delivery prices again.');
  const seller: any = sellers[0], pickup = storedPlace(seller.courierPickup);
  const { quote, fields } = quoteCommitFields(env.HANDOVER_CODE_KEY, token, { contexts: [{ k: 'recipient', id: seller.id }], buyer: sub, seller: seller.id, pickup, itemNgn: create.amount });
  // Kept on the buyer's account so the next deal starts with it (sealed; only they get it back).
  if (!abroad && fields.deliveryDropoff) await client.models.User.update({ id: sub, savedDropoff: fields.deliveryDropoff } as any).catch(() => undefined);
  return { ...fields, deliveryPickup: JSON.stringify(pickup), deliveryParcel: JSON.stringify({ weightKg: quote.weightKg, ...(quote.dims ? { dims: quote.dims } : {}) }), deliveryParcelConfirmed: false };
}
