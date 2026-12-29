// A chargeback is the buyer's bank pulling a card payment back. Until the bank decides, nothing more leaves the deal.
import { createActivityRecord } from './activity.utils';
import { updateAgreementIf } from './conditional-update';
import { plainMoney } from './currency.utils';
import { listAll } from './list-all';
import { V3_PREFIX } from './flutterwave-v3';
import { reversedIssue } from './payment-issue';
import { RULES } from './rules';

/** A provider event about a chargeback or a card dispute, whatever the provider calls it. */
export const isChargebackEvent = (eventType: unknown): boolean => /chargeback|dispute/i.test(String(eventType ?? ''));

/** The seller's money has left (or is leaving) the deal: a hold can no longer keep it. */
const PAID_OUT = ['PROCESSING_RELEASE', 'RELEASED'];
/** Nothing is waiting to be paid to the seller on these. */
const CLOSED = ['CANCELLED', 'REJECTED'];

const text = (v: unknown): string | null => (typeof v === 'string' && v.trim()) || (typeof v === 'number' && Number.isFinite(v)) ? String(v).trim() : null;

/**
 * The payment a chargeback event is about, or null. Looks for the charge by its id first, then by our reference.
 * The event's own `id` is only read as a charge id on events signed the newer way: hosted-card events use plain
 * numbers for everything, so a chargeback's number could be another payment's number.
 */
export async function findChargebackTransaction(client: any, data: any, isV3Event: boolean): Promise<any | null> {
  const chargeIds = [data?.charge_id, data?.charge?.id, data?.transaction_id, data?.transaction?.id, data?.txid, isV3Event ? null : data?.id]
    .map(text).filter((v): v is string => !!v);
  for (const id of chargeIds) for (const key of id.startsWith(V3_PREFIX) ? [id] : [id, `${V3_PREFIX}${id}`]) {
    const rows = await listAll<any>(nextToken => client.models.Transaction.transactionsByFlutterwaveId({ flutterwaveId: key }, { nextToken }));
    if (rows.length === 1 && rows[0].agreementId) return rows[0];
  }
  const references = [data?.tx_ref, data?.reference, data?.charge?.reference, data?.transaction?.tx_ref, data?.transaction?.reference]
    .map(text).filter((v): v is string => !!v);
  for (const reference of references) {
    const rows = await listAll<any>(nextToken => client.models.Transaction.transactionsByReference({ reference: reference }, { nextToken }));
    if (rows.length === 1 && rows[0].agreementId) return rows[0];
  }
  return null;
}

export type ChargebackOutcome = 'HELD' | 'ALREADY_PAID_OUT' | 'DEAL_CLOSED' | 'ALREADY_OPEN';

/**
 * Opens one staff case per charge, holds the payout while the money is still with Cleer, and tells both sides once.
 * The staff case is written last and is the "done" marker: a repeat of the event after it exists changes nothing, so
 * a hold staff have lifted is never put back by a late copy of the same event.
 */
export async function openChargeback(client: any, tx: any, agreement: any, data: any, actor = 'FLUTTERWAVE_WEBHOOK', { verified = true }: { verified?: boolean } = {}): Promise<ChargebackOutcome> {
  const chargeId = String(tx.flutterwaveId ?? tx.id);
  const id = `CHARGEBACK-${chargeId}`;
  const existing = await client.models.ExceptionCase.get({ id });
  if (existing.errors?.length) throw new Error('Chargeback review lookup failed');
  if (existing.data) return 'ALREADY_OPEN';

  const currency = String(data?.currency ?? tx.currency ?? agreement.currency ?? 'NGN');
  const amount = Number.isFinite(Number(data?.amount)) && Number(data?.amount) > 0 ? Number(data.amount) : Number(tx.amount ?? agreement.amount ?? 0);
  const paidOut = PAID_OUT.includes(agreement.status), closed = CLOSED.includes(agreement.status);
  const buyer = agreement.senderId ?? (agreement.initiatorRole === 'SENDER' ? agreement.initiatorId : null);
  const seller = agreement.recipientId ?? (agreement.initiatorRole === 'RECIPIENT' ? agreement.initiatorId : null);

  if (!paidOut && !closed) {
    // The existing payout hold: the payout sweeper, automatic release and the money reservation all stop on it.
    if (agreement.payoutHold !== true) {
      const held = await updateAgreementIf(client, { id: agreement.id, payoutHold: true, payoutHoldReason: 'CHARGEBACK', lastUpdatedBy: actor },
        { or: [{ payoutHold: { attributeExists: false } }, { payoutHold: { ne: true } }] });
      if (!held) {
        const latest = (await client.models.Agreement.get({ id: agreement.id })).data;
        if (latest?.payoutHold !== true) throw new Error('Chargeback hold could not be placed; retry required');
      }
    }
    // An unverified event (hosted checkout's shared code, no signature) only holds the payout: holding is safe, but a
    // forged one must not tell either person their payment was reversed. Staff confirm it with Flutterwave first.
    if (verified) {
      // Both people see it on the deal: the seller is told not to send, the buyer is asked to pay again.
      try {
        await client.models.Agreement.update({ id: agreement.id, paymentIssue: JSON.stringify(reversedIssue(amount, Number(agreement.amount ?? amount), currency, Date.now(), chargeId)), lastUpdatedBy: actor });
      } catch { /* the hold and the staff case are what protect the money; the screen can wait for staff */ }
      const say = reversalAlertText(amount, currency);
      await tellOnce(client, `${id}-SELLER`, seller, say.seller.heading, say.seller.body, agreement);
      await tellOnce(client, `${id}-BUYER`, buyer, say.buyer.heading, say.buyer.body, agreement);
    }
  }

  const state = paidOut
    ? (agreement.status === 'RELEASED' ? ' The money was already paid out to the seller, so no payout hold was placed.'
      : ' The payout to the seller was already being sent, so no payout hold was placed. Check whether it went out.')
    : closed ? ` The deal is ${String(agreement.status).toLowerCase()}, so there is no payout to hold. Check whether a refund already went back to the buyer, so they are not paid twice.`
    : ' The payout is on hold.';
  const created = await client.models.ExceptionCase.create({ id, kind: 'CHARGEBACK', severity: 'HIGH', status: 'OPEN', agreementId: agreement.id, userId: buyer ?? undefined,
    summary: `${verified ? 'The buyer\'s bank opened a chargeback' : 'UNVERIFIED: a hosted-checkout message reported a chargeback'} on charge ${chargeId} for ${plainMoney(amount, currency)}.${state}${verified ? '' : ' Neither person has been told.'}`,
    suggestedAction: verified
      ? 'Answer the chargeback in the Flutterwave dashboard with the delivery proof on this deal. Do not release or refund until it is decided.'
      : 'Check the Flutterwave dashboard for this chargeback first. If it is real, tell both people and answer it with the delivery proof. If there is none, lift the payout hold and treat the message as forged: the hosted-checkout webhook code may have leaked.',
    createdAt: new Date().toISOString() });
  if (created.errors?.length) {
    const check = await client.models.ExceptionCase.get({ id });
    if (check.errors?.length || !check.data) throw new Error('Chargeback review could not be saved');
  }
  return paidOut ? 'ALREADY_PAID_OUT' : closed ? 'DEAL_CLOSED' : 'HELD';
}

/**
 * Alerts-Map / Edge-Pay-Reversed: what each side is told when the buyer's bank pulls a card payment back. The
 * seller's alert leads with the action (don't send it) because an item sent now may not be paid for. Both open
 * the deal, where the reversed-payment screen explains the rest.
 */
export function reversalAlertText(amount: number, currency: string) {
  return {
    seller: { heading: 'A card payment was reversed',
      body: `The buyer’s bank reversed the ${plainMoney(amount, currency)} card payment, so it is no longer held. Don’t send the item, or stop the delivery if you can. If you already sent it, tell us now.` },
    buyer: { heading: 'Your bank reversed this payment',
      body: 'Your bank has questioned this payment. The deal is paused. Contact Cleer Support if you didn’t ask for this.' },
  };
}

/** One message per person per chargeback: the fixed id makes a repeat a no-op. A failed message never undoes the hold. */
async function tellOnce(client: any, activityId: string, userId: string | null | undefined, heading: string, body: string, agreement: any) {
  if (!userId) return;
  try {
    if ((await client.models.Activity.get({ id: activityId })).data) return;
    await createActivityRecord(client, userId, 'PAYMENT', heading, body, agreement.id, undefined, agreement.description, activityId);
  } catch (e) {
    console.error(JSON.stringify({ level: 'ERROR', message: 'CHARGEBACK_NOTICE_FAILED', activityId, error: String((e as Error)?.message ?? e).slice(0, 200) }));
  }
}
