import { EXPIRED_CHECKOUT_ACTOR } from './checkout-attempt-policy';
import { milestonesOf } from './milestones-of';
import { collaboratorPayoutsComplete } from './collaborator-payouts';
import { listPayouts } from './funding-deps';
import { storefrontStockStore } from './storefront-stock';
import { deliverByFor } from './cancel';
import { listAll } from './list-all';
import { createActivityRecord } from './activity.utils';
import { FEE_POLICY } from './rules';
import { createHash, randomBytes } from 'node:crypto';
import { isSideLedgerPayout } from './side-ledger';
import { plainMoney } from './currency.utils';

export async function moneyRecord(client: any, model: string, id: string) {
  const r = await client.models[model].get({ id });
  if (r.errors?.length || !r.data) throw new Error(`${model} read failed`);
  return r.data;
}
/** Conditional writes must return a record. Lost races are retried, never acknowledged as success. */
export async function moneyUpdate(client: any, model: string, input: any, condition: any) {
  const query = `mutation Settle${model}($input: Update${model}Input!, $condition: Model${model}ConditionInput) { update${model}(input: $input, condition: $condition) { id } }`;
  const r = await client.graphql({ query, variables: { input, condition } });
  if (r.errors?.length || !r.data?.[`update${model}`]) throw new Error(`${model} settlement changed or unavailable; retry required`);
}
const statusIs = (status: string) => ({ status: { eq: status } });
const actor = 'FLUTTERWAVE_WEBHOOK';

async function createDraftTrustedPerson(client: any, agreement: any) {
  if (!agreement.trustedPersonDraft) return;
  let draft: any;
  try {
    draft = JSON.parse(agreement.trustedPersonDraft);
  } catch {
    return;
  }
  if (
    typeof draft.name !== 'string' ||
    !draft.name.trim() ||
    typeof draft.phone !== 'string' ||
    !/^\+234\d{10}$/.test(draft.phone)
  ) return;

  const relationship = ['PARENT', 'SIBLING', 'SPOUSE', 'FRIEND', 'OTHER'].includes(draft.relationship)
    ? draft.relationship
    : 'OTHER';
  const existingResult = await client.models.TrustedPerson.trustedPeopleByAgreement({
    agreementId: agreement.id,
  });
  if (existingResult.errors?.length) return;
  const existing = existingResult.data ?? [];
  const active = existing.find((person: any) => person.status !== 'REVOKED');
  if (active) {
    await moneyUpdate(
      client,
      'Agreement',
      { id: agreement.id, trustedPersonId: active.id, lastUpdatedBy: actor },
      statusIs(agreement.status),
    );
    agreement.trustedPersonId = active.id;
    return;
  }
  const token = randomBytes(18).toString('base64url');
  const tokenHash = createHash('sha256').update(token).digest('hex');
  const now = Date.now();
  const ownerId = agreement.senderId ?? agreement.initiatorId;
  if (!ownerId) return;
  const created = await client.models.TrustedPerson.create({
    ownerId,
    agreementId: agreement.id,
    name: draft.name.trim().slice(0, 120),
    phoneE164: draft.phone,
    relationship,
    canReport: true,
    canRelease: false,
    tokenHash,
    linkExpiresAt: new Date(now + 21 * 86_400_000).toISOString(),
    status: 'INVITED',
    checks: [],
    // The buyer only: this row holds the handover code the trusted person gives at collection, so the seller must
    // never be able to read it.
    participants: [ownerId],
  });
  if (created.errors?.length || !created.data) return;

  await moneyUpdate(
    client,
    'Agreement',
    { id: agreement.id, trustedPersonId: created.data.id, lastUpdatedBy: actor },
    statusIs(agreement.status),
  );
  agreement.trustedPersonId = created.data.id;

  try {
    const link = `${process.env.PUBLIC_WEB_BASE ?? 'https://cleerpayments.com'}/t/${token}`;
    const { getMessaging } = await import('./providers/messaging-provider');
    await getMessaging().sendSms(
      draft.phone,
      agreement.category === 'physical_goods' || agreement.category === 'PHYSICAL_GOODS'
        ? `Cleer: ${draft.name.split(' ')[0]} was asked to receive and check a delivery. Open ${link}`
        : `Cleer: ${draft.name.split(' ')[0]} was asked to check a job on site and confirm or report each stage. Open ${link}`,
    );
  } catch (error) {
    console.error('TRUSTED_PERSON_SMS_FAILED', error);
  }
}

/**
 * A successful money row is NOT a completion marker for its agreement projection.
 * The payment fee on the Transaction is the one set when the payment was started (the fee the buyer was charged).
 * Refunds keep it back (rules.ts refundGatewayFee), so no settlement path rewrites it: the webhook, the payment check
 * and the reconcile sweep then leave the same fee, and the same refund, for the same charge.
 */
export async function settleFunding(client: any, txId: string, chargeId: string, changedBy = actor) {
  const tx = await moneyRecord(client, 'Transaction', txId);
  if (tx.status === 'CANCELLED' && tx.lastUpdatedBy === EXPIRED_CHECKOUT_ACTOR) {
    const agreement = await moneyRecord(client, 'Agreement', tx.agreementId);
    const id = `SUPERSEDED-COLLECTION-${chargeId}`;
    const review = await client.models.ExceptionCase.get({ id });
    if (review.errors?.length) throw new Error('Superseded checkout review could not be checked');
    if (!review.data) {
      const filed = await client.models.ExceptionCase.create({ id, kind: 'OTHER', severity: 'HIGH', status: 'OPEN',
        agreementId: agreement.id, userId: tx.owner,
        summary: `Charge ${chargeId} arrived for an expired checkout`,
        suggestedAction: 'Verify and refund this charge separately. It must not fund the current agreement.',
      });
      if (filed.errors?.length && !(await client.models.ExceptionCase.get({ id })).data) throw new Error('Superseded checkout review could not be saved');
      // The payer is told once, with the case that is raised once per charge. Nothing refunds this charge by itself:
      // staff return it from the case above.
      const payer = tx.owner ?? agreement.senderId ?? agreement.initiatorId;
      if (!filed.errors?.length && payer) {
        try {
          await createActivityRecord(client, payer, 'PAYMENT', 'Payment on an old payment page',
            'Your payment came in on an old payment page for this deal, so it hasn’t paid for the deal. Cleer will send it back to you, or our support team will contact you.',
            agreement.id, undefined, agreement.description);
        } catch (error) {
          console.error('SUPERSEDED_PAYMENT_NOT_TOLD', error);
        }
      }
    }
    return { agreement, late: false, closed: true };
  }
  if (tx.status === 'SUCCESSFUL' && tx.flutterwaveId !== chargeId) {
    const agreement = await moneyRecord(client, 'Agreement', tx.agreementId);
    const id = `DUPLICATE-COLLECTION-${chargeId}`;
    const review = await client.models.ExceptionCase.get({ id });
    if (review.errors?.length) throw new Error('Duplicate collection review could not be checked');
    // The hold goes on with the case, once. A later re-check never puts back a hold staff have lifted.
    if (!review.data) await moneyUpdate(client, 'Agreement', { id: agreement.id, payoutHold: true, payoutHoldReason: 'DUPLICATE_COLLECTION' }, statusIs(agreement.status));
    if (!review.data) {
      const filed = await client.models.ExceptionCase.create({ id, kind: 'OTHER', severity: 'HIGH', status: 'OPEN',
        agreementId: agreement.id, userId: agreement.senderId,
        summary: `Charge ${chargeId} repeated the reference for charge ${tx.flutterwaveId}`,
        suggestedAction: `Verify charge ${chargeId} and return only the duplicate through Flutterwave.`,
      });
      if (filed.errors?.length && !(await client.models.ExceptionCase.get({ id })).data) throw new Error('Duplicate collection review could not be saved');
    }
    return { agreement, late: false, closed: true };
  }
  const keepVan = typeof tx.flutterwaveId === 'string' && tx.flutterwaveId.startsWith('van_') && tx.flutterwaveId !== chargeId && !tx.virtualAccountId;
  await moneyUpdate(client, 'Transaction', { id: tx.id, status: 'SUCCESSFUL', lastUpdatedBy: changedBy, flutterwaveId: chargeId, ...(keepVan ? { virtualAccountId: tx.flutterwaveId } : {}) },
    { ...statusIs(tx.status), flutterwaveId: tx.flutterwaveId == null ? { attributeExists: false } : { eq: tx.flutterwaveId } });
  let a = await moneyRecord(client, 'Agreement', tx.agreementId);
  const other = await listAll<any>(nextToken => client.models.Transaction.transactionsByAgreement({ agreementId: a.id }, { filter: { status: { eq: 'SUCCESSFUL' } }, nextToken }));
  if (other.some(t => t.id !== tx.id && t.flutterwaveId !== chargeId)) {
    // The caller opens the late-payment case after this. Once it exists the hold was placed and handled: a re-check
    // must not put it back after staff refunded the extra payment and lifted it.
    const handled = await client.models.ExceptionCase.get({ id: `LATE-PAYMENT-${tx.id}` });
    if (handled.errors?.length) throw new Error('Late payment review could not be checked');
    if (!handled.data) await moneyUpdate(client, 'Agreement', { id: a.id, payoutHold: true, payoutHoldReason: 'DUPLICATE_COLLECTION' }, statusIs(a.status));
    return { agreement: a, late: true };
  }
  const active = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'DISPUTED', 'RELEASED'];
  const now = Date.now();
  const expiryReason = a.bookingStartsAt && Date.parse(a.bookingStartsAt) <= now
    ? 'BOOKING_EXPIRED'
    : a.retainerMonth && a.payBy && Date.parse(a.payBy) <= now
    ? 'RETAINER_EXPIRED'
    : null;
  if (expiryReason && (a.status === 'AWAITING_FUNDING' ||
      (a.status === 'CANCELLED' && a.cancelReason === 'PAY_EXPIRED'))) {
    // Provider confirmation can arrive after a time-bound agreement has closed.
    const patch = {
      status: 'CANCELLED', cancelReason: expiryReason, statusReason: `CANCEL:${expiryReason}`,
      cancelledAt: a.cancelledAt ?? new Date(now).toISOString(),
      refundRequestedAt: new Date(now).toISOString(), lastUpdatedBy: changedBy,
    };
    await moneyUpdate(client, 'Agreement', { id: a.id, ...patch }, {
      ...statusIs(a.status), ...(a.status === 'CANCELLED' ? { cancelReason: { eq: 'PAY_EXPIRED' } } : {}),
    });
    return { agreement: { ...a, ...patch }, late: false };
  }
  if (['CANCELLED', 'REJECTED'].includes(a.status)) {
    const wasSettled = tx.status === 'SUCCESSFUL' && tx.flutterwaveId === chargeId;
    const alreadyFunded = wasSettled && a.fundedAt && a.cancelledAt && a.fundedAt <= a.cancelledAt;
    if (alreadyFunded || ['STOCK_UNAVAILABLE', 'BOOKING_EXPIRED', 'RETAINER_EXPIRED'].includes(a.cancelReason)) {
      return { agreement: a, late: false, closed: true };
    }
    if (wasSettled) {
      const refunds = await listAll<any>(nextToken => client.models.Refund.refundsByCharge({ chargeId },
        { filter: { agreementId: { eq: a.id } }, nextToken }));
      if (refunds.length) return { agreement: a, late: false, closed: true };
    }
    // A late payment on a deal closed for a known reason goes back through the normal refund: refundRequestedAt starts
    // process-refund, as staff's "Issue refund" does. That re-verifies the charge with Flutterwave, keeps the fee as for
    // any refund, never refunds twice and opens a staff case if it can't send. Once the late-payment case exists this was
    // handled, so a re-check never asks again. A deal closed with no reason is left to staff: process-refund refuses it.
    const handled = await client.models.ExceptionCase.get({ id: `LATE-PAYMENT-${tx.id}` });
    if (handled.errors?.length) throw new Error('Late payment review could not be checked');
    if (handled.data || !Object.prototype.hasOwnProperty.call(FEE_POLICY, a.cancelReason ?? '')) return { agreement: a, late: true };
    const refundRequestedAt = new Date(now).toISOString();
    await moneyUpdate(client, 'Agreement', { id: a.id, refundRequestedAt, lastUpdatedBy: changedBy }, { ...statusIs(a.status), cancelReason: { eq: a.cancelReason } });
    return { agreement: { ...a, refundRequestedAt }, late: true, refundStarted: true };
  }
  if (!active.includes(a.status)) {
    if (!['DRAFT', 'AWAITING_FUNDING', 'AWAITING_RECIPIENT'].includes(a.status)) throw new Error('Unsupported funding state');
    const legacy = a.initiatorRole === 'SENDER' && !a.acceptedAt;
    const next = legacy ? 'AWAITING_RECIPIENT' : 'FUNDED';
    const funded = { status: next, lastUpdatedBy: changedBy,
      ...(!legacy ? { fundedAt: a.fundedAt ?? new Date(now).toISOString(), deliverBy: a.deliverBy ?? deliverByFor(a, now) } : {}) };
    if (a.storefrontQuantity != null) {
      if (a.status !== 'AWAITING_FUNDING' || next !== 'FUNDED' || !a.storefrontListingId) {
        throw new Error('Invalid storefront funding state');
      }
      const cancelled = {
        status: 'CANCELLED', lastUpdatedBy: changedBy, cancelReason: 'STOCK_UNAVAILABLE',
        statusReason: 'CANCEL:STOCK_UNAVAILABLE', cancelledAt: new Date(now).toISOString(),
      };
      const stock = client.storefrontStock ?? storefrontStockStore();
      if (!await stock.settle(a, funded, cancelled)) return { agreement: { ...a, ...cancelled }, late: false };
    } else {
      await moneyUpdate(client, 'Agreement', { id: a.id, ...funded }, statusIs(a.status));
    }
    a = { ...a, status: next };
  }
  if (a.status === 'FUNDED' && !a.trustedPersonId) {
    await createDraftTrustedPerson(client, a);
  }
  // Retain the FUNDED stream event: account volume and payment-link projections consume it.
  if (a.status === 'FUNDED') {
    await moneyUpdate(client, 'Agreement', { id: a.id, status: 'IN_PROGRESS', lastUpdatedBy: changedBy }, statusIs('FUNDED'));
    a = { ...a, status: 'IN_PROGRESS' };
  }
  // Retry-safe initialization; never reset a delivered/released/disputed milestone.
  if (a.disbursementType === 'MILESTONES' && ['FUNDED', 'IN_PROGRESS'].includes(a.status)) {
    const milestones = await milestonesOf<any>(client, a.id, { order: { eq: 0 } });
    for (const m of milestones) if (m.status === 'PENDING') await moneyUpdate(client, 'Milestone', { id: m.id, status: 'IN_PROGRESS', lastUpdatedBy: changedBy }, statusIs('PENDING'));
  }
  return { agreement: a, late: false };
}

/** Verified failures cannot overwrite a success that committed concurrently. */
export async function settleMoneyFailure(client: any, model: 'Transaction' | 'Payout' | 'Refund', id: string, status: 'FAILED' | 'CANCELLED', failureReason?: string, changedBy = 'SYSTEM') {
  const row = await moneyRecord(client, model, id);
  if (row.status === 'SUCCESSFUL' || (model === 'Transaction' && row.lastUpdatedBy === EXPIRED_CHECKOUT_ACTOR)) return;
  await moneyUpdate(client, model, { id, status, lastUpdatedBy: changedBy, ...(failureReason ? { failureReason } : {}) }, statusIs(row.status));
  if (model === 'Refund' && status === 'FAILED' && row.status !== 'FAILED') await flagFailedRefund(client, row);
  if (model === 'Payout' && status === 'FAILED' && row.status !== 'FAILED' && isSideLedgerPayout(row)) await flagFailedSidePayout(client, row);
}

/**
 * A deal's failed payout is tried again by the payout sweep, and held for staff after three tries. A payout with no deal
 * behind it (side-ledger.ts) is not tried again by anything, so staff get a case and the person is told, once.
 */
async function flagFailedSidePayout(client: any, payout: any) {
  try {
    const insurance = String(payout.id).startsWith('INSURE-');
    const amount = plainMoney(Number(payout.amount ?? 0), payout.currency ?? 'NGN');
    const made = await client.models.ExceptionCase.create({ id: `PAYOUT-FAILED-${payout.id}`, kind: 'PAYOUT_FAILED', severity: 'HIGH', status: 'OPEN',
      ...(insurance ? { agreementId: String(payout.id).slice('INSURE-'.length) } : {}), ...(payout.payeeId ? { userId: payout.payeeId } : {}),
      summary: `${insurance ? 'Insurance payout' : 'Bank check return'} of ${amount} failed at the bank: ${payout.reference ?? payout.id}`,
      suggestedAction: 'Nothing reached the account and nothing will retry it. Check the reason in Flutterwave, confirm the account with the person, then send it by hand.',
      createdAt: new Date().toISOString() });
    if (!made.errors?.length && payout.payeeId) await createActivityRecord(client, payout.payeeId, 'PAYMENT',
      insurance ? 'Insurance payout delayed' : 'Money back delayed',
      `The ${amount} we sent did not reach your bank. Our team is checking it and will contact you. Your money is safe.`);
  } catch (error) {
    console.error('PAYOUT_FAILED_NOT_FLAGGED', error);
  }
}

/** A refund the provider gave up on leaves the buyer's money with Cleer. Staff get a case and the buyer is told, once. */
async function flagFailedRefund(client: any, refund: any) {
  try {
    const { data: a } = await client.models.Agreement.get({ id: refund.agreementId });
    const buyer = a?.senderId ?? a?.initiatorId;
    const made = await client.models.ExceptionCase.create({ id: `REFUND-FAILED-${refund.id}`, kind: 'PAYOUT_FAILED', severity: 'HIGH', status: 'OPEN', agreementId: refund.agreementId, userId: buyer,
      summary: `Refund of ${refund.currency ?? 'NGN'} ${refund.amount} failed after it was sent to the provider`,
      suggestedAction: a?.status === 'RELEASED'
        ? 'Check the original refund in Flutterwave. Use “Retry failed partial refund” on the deal when available.'
        : 'The buyer has not been paid back. Check why it failed in Flutterwave, then use “Issue refund” on a cancelled deal.', createdAt: new Date().toISOString() });
    if (!made.errors?.length && buyer) await createActivityRecord(client, buyer, 'PAYMENT', 'Refund delayed',
      'Your refund did not go through at the bank. Our team is checking it now. Your money is safe.', refund.agreementId);
  } catch (error) {
    console.error('REFUND_FAILED_NOT_FLAGGED', error);
  }
}

/** Resume parent/milestone updates even if an earlier delivery already marked the payout successful. */
export async function settlePayout(client: any, payoutId: string, changedBy = actor) {
  const p = await moneyRecord(client, 'Payout', payoutId);
  if (p.status !== 'SUCCESSFUL') {
    await moneyUpdate(client, 'Payout', {
      id: p.id, status: 'SUCCESSFUL', lastUpdatedBy: changedBy, settledAt: new Date().toISOString(),
    }, statusIs(p.status));
  }
  // Courier insurance and bank-check returns are filed under their own ledgers (shared/side-ledger.ts): no deal to move on.
  if (isSideLedgerPayout(p)) return;
  const a = await moneyRecord(client, 'Agreement', p.agreementId);
  // A provider success must not undo a dispute or cancellation that won the race.
  if (!['PROCESSING_RELEASE', 'IN_PROGRESS', 'FUNDED', 'READY_FOR_RELEASE', 'RELEASED'].includes(a.status)) {
    const id = `PAYOUT-STATE-${p.id}`;
    const old = await client.models.ExceptionCase.get({ id });
    if (old.errors?.length) throw new Error('Payout state review lookup failed');
    if (!old.data) {
      const r = await client.models.ExceptionCase.create({ id, kind: 'PAYOUT_FAILED', severity: 'HIGH', status: 'OPEN', agreementId: a.id,
        summary: `Provider confirmed payout while agreement is ${a.status}`, suggestedAction: 'Reconcile the confirmed payout before deciding any dispute or refund. Do not send the payout again.', createdAt: new Date().toISOString() });
      if (r.errors?.length) { const check = await client.models.ExceptionCase.get({ id }); if (check.errors?.length || !check.data) throw new Error('Payout state review could not be saved'); }
    }
    return;
  }
  if (!p.milestoneId) {
    if (p.payeeId && !collaboratorPayoutsComplete(a, await listPayouts(client, a.id))) return;
    if (a.status === 'PROCESSING_RELEASE') await moneyUpdate(client, 'Agreement', { id: a.id, status: 'RELEASED', releasedAt: new Date().toISOString(), lastUpdatedBy: changedBy }, statusIs(a.status));
    return;
  }
  const m = await moneyRecord(client, 'Milestone', p.milestoneId);
  if (m.agreementId !== a.id) throw new Error('Milestone payout parent mismatch');
  if (m.status === 'PROCESSING_RELEASE') await moneyUpdate(client, 'Milestone', { id: m.id, status: 'RELEASED', lastUpdatedBy: changedBy }, statusIs(m.status));
  else if (m.status !== 'RELEASED') return;
  // This stage was just marked released: the index may not show that yet, so our own copy is laid over what is read.
  const all = (await milestonesOf<any>(client, a.id))
    .map(x => x.id === m.id && m.status === 'PROCESSING_RELEASE' ? { ...x, status: 'RELEASED' } : x)
    .sort((x, y) => x.order - y.order);
  if (!all.length) throw new Error('Milestones missing during settlement');
  if (all.every(x => x.status === 'RELEASED')) {
    if (a.status !== 'RELEASED') await moneyUpdate(client, 'Agreement', { id: a.id, status: 'RELEASED', releasedAt: new Date().toISOString(), lastUpdatedBy: changedBy }, statusIs(a.status));
  } else {
    const next = all.find(x => x.status !== 'RELEASED');
    if (next?.status === 'PENDING') await moneyUpdate(client, 'Milestone', { id: next.id, status: 'IN_PROGRESS', lastUpdatedBy: changedBy }, statusIs('PENDING'));
  }
}
