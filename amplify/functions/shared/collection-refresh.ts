import { checkoutAmount, EXPIRED_CHECKOUT_ACTOR } from './checkout-attempt-policy';
import { listChargesByReference } from './flutterwave.client';
import { createActivityRecord } from './activity.utils';
import { createFundingDeps } from './funding-deps';
import { cardCountry, evaluateCharge, isChargeBoundToAgreement, isChargeSuccessful } from './funding-check';
import { foreignCardFundingTarget, fundingTarget } from './level-perks';
import { moneyRecord, settleFunding, settleMoneyFailure } from './payment-settlement';
import { chargePayerName, nameCheckIssue, overpaidIssue, parsePaymentIssue, payerNameVerdict, underpaidIssue, type PaymentIssue } from './payment-issue';
import { plainMoney } from './currency.utils';
import { tellSellerNameCheck } from './deal-nudges';
import { saveCardAfterVerifiedCharge } from './saved-card-vault';

/** Polling and reconciliation have the same authority as a webhook: provider-verified facts only. */
export async function refreshCollection(client: any, txId: string, token: string, businessEnv: string) {
  const tx = await moneyRecord(client, 'Transaction', txId);
  const a = await moneyRecord(client, 'Agreement', tx.agreementId);
  const deps = createFundingDeps(client, token, businessEnv);
  if (tx.status === 'SUCCESSFUL' && tx.virtualAccountId) {
    const received = await deps.listVirtualAccountCharges(tx.virtualAccountId);
    for (const extra of received) {
      if (extra?.id && extra.id !== tx.flutterwaveId && isChargeSuccessful(extra) &&
          isChargeBoundToAgreement(extra, a.id, tx.reference) && Number(extra.amount) > 0) {
        await settleFunding(client, tx.id, extra.id, 'SYSTEM:COLLECTION_REFRESH');
      }
    }
  }
  const charges = tx.flutterwaveId.startsWith('requested_') ? await listChargesByReference(tx.reference, token, businessEnv) : tx.flutterwaveId.startsWith('van_')
    ? await deps.listVirtualAccountCharges(tx.flutterwaveId)
    : [await deps.fetchCharge(tx.flutterwaveId)];
  if (tx.status === 'CANCELLED' && tx.lastUpdatedBy === EXPIRED_CHECKOUT_ACTOR) {
    for (const c of charges) {
      if (c?.id && isChargeSuccessful(c) && isChargeBoundToAgreement(c, a.id, tx.reference)) {
        await settleFunding(client, tx.id, c.id, 'SYSTEM:COLLECTION_REFRESH');
      }
    }
    return;
  }
  const charge = charges.find((c: any) => c && evaluateCharge(c, a, tx.reference, fundingTarget(a), foreignCardFundingTarget(a)).ok);
  // Collected but unusable money (short or wrong currency) for this payment's reference still needs a refund.
  if (!charge) for (const c of charges) {
    const check = c ? evaluateCharge(c, a, tx.reference, fundingTarget(a), foreignCardFundingTarget(a)) : null;
    if (check && !check.ok && ['UNDERPAID', 'FOREIGN_CARD_UNDERPAID', 'CURRENCY_MISMATCH'].includes(check.reason)) await flagRejectedFunding(client, a, c, check.reason);
  }
  if (charge?.id) {
    const claims = await deps.listTransactionsByChargeId(charge.id);
    if (claims.some(c => c.agreementId !== a.id)) throw new Error('CHARGE_REUSED');
    const settled = await settleFunding(client, tx.id, charge.id, 'SYSTEM:COLLECTION_REFRESH');
    if (settled.late) await flagFundingReview(client, settled.agreement, tx, settled.refundStarted);
    else if (!settled.closed) await flagFundingIssues(client, settled.agreement, charge,
      expectedCollection({ ...a, status: 'AWAITING_FUNDING' }, charge, tx));
    // Saved only now the payment is verified and settled, and only if the buyer asked (shared/saved-cards.ts). Never throws.
    if (!settled.closed) await saveCardAfterVerifiedCharge(client, tx.id, charge.id);
    return;
  }
  // An empty virtual account or an underpayment is not an authorization to erase a later deposit.
  if (!tx.flutterwaveId.startsWith('van_') && charges[0]?.reference === tx.reference) {
    const status = String(charges[0]?.status).toLowerCase();
    if (status === 'failed' || status === 'voided') await settleMoneyFailure(client, 'Transaction', tx.id, status === 'failed' ? 'FAILED' : 'CANCELLED', undefined, 'SYSTEM:COLLECTION_REFRESH');
  }
}

/**
 * A payment the deal didn't need: it arrived after the deal closed, or another payment had already paid it. When
 * settlement started the refund itself (a closed deal, payment-settlement.ts), the buyer is told it is on its way back;
 * otherwise staff return it from this case, and the buyer is told just that.
 */
export async function flagFundingReview(client: any, a: any, tx: any, refundStarted = false) {
  const closed = ['CANCELLED', 'REJECTED'].includes(a.status);
  const later = 'Our team will send it back to you, or our support team will contact you.';
  await moneyReview(client, `LATE-PAYMENT-${tx.id}`, a, `Payment arrived while agreement was ${a.status}`,
    refundStarted
      ? 'A refund of this payment was started automatically (process-refund). Check that it completes. Do not refund it again or reopen the agreement.'
      : 'Reconcile all collected charges and refund the late or duplicate payment through the provider. Do not reopen the agreement.',
    refundStarted ? 'Your payment arrived after this deal closed, so it wasn’t used. Cleer has started sending it back to your payment method.'
      : closed ? `Your payment arrived after this deal closed, so it wasn’t used. ${later}`
      : `We received another payment for this deal that it didn’t need, so it wasn’t used. ${later}`,
    refundStarted ? 'Late payment going back' : undefined);
}

/** Money the provider collected that can't fund the agreement (short, wrong currency, wrong reference): refund, never fund. */
export async function flagRejectedFunding(client: any, a: any, charge: any, reason: string) {
  if (!charge?.id) return;
  if (reason === 'UNDERPAID' && Number.isFinite(Number(charge.amount))) {
    await setPaymentIssue(client, a, underpaidIssue(Number(charge.amount), fundingTarget(a), String(charge.currency ?? a.currency ?? 'NGN'), Date.now(), String(charge.id)));
  }
  await moneyReview(client, `FUNDING-REJECTED-${charge.id}`, a, `Collected charge ${charge.id} rejected: ${reason} (${charge.amount ?? '?'} ${charge.currency ?? ''})`,
    'Confirm the charge and any fee the provider retained before recording the refund amount. Keep the agreement unfunded.',
    reason === 'FOREIGN_CARD_UNDERPAID' ? 'This card was issued outside Nigeria, which costs more to process. Your payment will be refunded. Pay again by bank transfer, or choose “card from outside Nigeria” if you see that option.'
      : reason === 'UNDERPAID' ? 'We received less than the agreed amount, so the agreement isn’t funded. Cleer will check your refund, then you can pay the exact amount.' : 'We received a payment we couldn’t match to this agreement. Cleer will refund it to your payment method.');
}

/** One staff case per money event, and one message to the payer the first time it's raised. */
async function moneyReview(client: any, id: string, a: any, summary: string, suggestedAction: string, buyerText: string,
    heading = 'Payment needs a refund', kind = 'OTHER', severity = 'HIGH') {
  const old = await client.models.ExceptionCase.get({ id });
  if (old.errors?.length) throw new Error('Payment review lookup failed');
  if (old.data) return;
  const r = await client.models.ExceptionCase.create({ id, kind, severity, status: 'OPEN', agreementId: a.id, userId: a.senderId ?? a.initiatorId,
    summary, suggestedAction, createdAt: new Date().toISOString() });
  if (r.errors?.length) { const check = await client.models.ExceptionCase.get({ id }); if (check.errors?.length || !check.data) throw new Error('Payment review could not be saved'); return; }
  const payer = a.senderId ?? a.initiatorId;
  if (payer) { try { await createActivityRecord(client, payer, 'PAYMENT', heading, buyerText, a.id, undefined, a.description); } catch { /* the staff case already exists */ } }
}

/**
 * What this charge had to bring in, read from the deal as it was before the charge funded it (a funded deal's target
 * drops to the bare amount): the buyer total, or the dearer total for a card issued outside Nigeria.
 */
export function expectedCollection(unpaidAgreement: any, charge: any, tx?: { id?: string; amount?: number }): number {
  const country = cardCountry(charge);
  const original = checkoutAmount(tx);
  return country && country !== 'NG'
    ? Math.max(original ?? 0, foreignCardFundingTarget(unpaidAgreement))
    : original ?? fundingTarget(unpaidAgreement);
}

/** Keeps the first record of a problem: a repeat of the same event never moves its deadline or wipes an answer. */
async function setPaymentIssue(client: any, a: any, issue: PaymentIssue) {
  const old = parsePaymentIssue(a.paymentIssue);
  if (old && old.kind === issue.kind && old.chargeId === issue.chargeId) return;
  try {
    await client.models.Agreement.update({ id: a.id, paymentIssue: JSON.stringify(issue), lastUpdatedBy: 'SYSTEM:PAYMENT_ISSUE' });
  } catch (e) {
    console.error(JSON.stringify({ level: 'ERROR', message: 'PAYMENT_ISSUE_NOT_SAVED', agreementId: a.id, kind: issue.kind, error: String((e as Error)?.message ?? e).slice(0, 200) }));
  }
}

/**
 * After a charge funded a deal: money above what was needed goes back to the buyer (a staff refund case, as for any
 * collected money Cleer can't use), and a transfer from an account in another name is held for a quick check, so a
 * stolen account can't pay here. Neither undoes the funding. A failure here never fails the webhook.
 */
export async function flagFundingIssues(client: any, a: any, charge: any, mustCover: number) {
  try {
    const amount = Number(charge?.amount);
    if (!charge?.id || !Number.isFinite(amount)) return;
    const currency = String(charge.currency ?? a.currency ?? 'NGN');
    const over = overpaidIssue(amount, mustCover, currency, Date.now(), String(charge.id));
    if (over) {
      await setPaymentIssue(client, a, over);
      const extra = Math.round((amount - mustCover) * 100) / 100;
      await moneyReview(client, `OVERPAID-${charge.id}`, a, `Charge ${charge.id} paid ${plainMoney(amount, currency)} for a deal that needed ${plainMoney(mustCover, currency)}.`,
        `Refund the extra ${plainMoney(extra, currency)} to the buyer through the provider. The deal itself is funded; do not refund the rest.`,
        `You sent ${plainMoney(extra, currency)} more than the total. The deal is paid, and Cleer is sending the extra back to your bank.`, 'Extra payment going back');
    }
    const payer = chargePayerName(charge);
    if (!payer) return;
    const buyerId = a.senderId ?? (a.initiatorRole === 'SENDER' ? a.initiatorId : null);
    const buyer = buyerId ? (await client.models.User.get({ id: buyerId })).data : null;
    const names = [[buyer?.firstName, buyer?.lastName].filter(Boolean).join(' '), a.senderName];
    if (payerNameVerdict(payer, names) !== 'MISMATCH') return;
    if (over) return; // one problem at a time on the screen; staff see both cases
    // Raised once per charge. A re-check (which the buyer can ask for at any time) must not put back a hold the buyer
    // already cleared by saying who sent it, or one staff lifted: the case for this charge says it was raised.
    const raised = await client.models.ExceptionCase.get({ id: `PAYER-NAME-${charge.id}` });
    if (raised.errors?.length) throw new Error('Payer name review lookup failed');
    if (raised.data) return;
    await setPaymentIssue(client, a, nameCheckIssue(amount, mustCover, currency, Date.now(), payer, String(charge.id)));
    if (a.payoutHold !== true) {
      await client.models.Agreement.update({ id: a.id, payoutHold: true, payoutHoldReason: 'PAYER_NAME_CHECK', lastUpdatedBy: 'SYSTEM:PAYMENT_ISSUE' });
    }
    // Alerts-Map: the seller is told the money is in and held for a check (never the payer's name). Once per charge.
    await tellSellerNameCheck(client, a, amount, currency, String(charge.id)).catch(() => undefined);
    await moneyReview(client, `PAYER-NAME-${charge.id}`, a, `Charge ${charge.id} came from an account named "${payer}", not the buyer.`,
      'The buyer is asked who sent it. Family or their own business: the hold lifts when they answer. "I don\u2019t know this sender": refund it to the account it came from.',
      'The transfer came from an account in another name. Open the deal and tell us who sent it, so the deal can go on.', 'Who sent this payment?', 'NAME_MISMATCH', 'MEDIUM');
  } catch (e) {
    console.error(JSON.stringify({ level: 'ERROR', message: 'FUNDING_ISSUE_CHECK_FAILED', agreementId: a?.id, error: String((e as Error)?.message ?? e).slice(0, 200) }));
  }
}
