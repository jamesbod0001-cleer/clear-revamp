import type { LambdaFunctionURLHandler } from 'aws-lambda';
import { holdForNewBank } from '../shared/new-bank-hold';
import { createHmac, timingSafeEqual } from 'node:crypto';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/bank-check-webhook';
import type { Schema } from '../../data/resource';
import { nameMatchScore } from '../shared/name-match';
import { bankNameOutcome } from '../shared/bank-check-outcome';
import { createActivityRecord } from '../shared/activity.utils';
import { getBaseUrl, tokenFromProcessEnv } from '../shared/flutterwave.client';
import { RULES, payoutSendCost } from '../shared/rules';
import { plainMoney } from '../shared/currency.utils';
import { BANK_CHECK_LEDGER } from '../shared/side-ledger';
import { isDefiniteFailure } from '../shared/payout-outcome';
import { moneyUpdate, settleMoneyFailure } from '../shared/payment-settlement';

const logger = new Logger({ serviceName: 'bank-check-webhook' });
/**
 * The Lambda has 20 s; the reads, the Payout row and the token (5 s at most) come first. A transfer that doesn't
 * answer in 10 s is left pending: the catch below treats it as "may have gone", never as a refusal.
 */
export const RETURN_TRANSFER_TIMEOUT_MS = 10_000;
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

/**
 * F4 · inbound credit to the Cleer Verify collection account (Flutterwave virtual account / Providus webhook).
 * Expected JSON (normalise your provider's payload in parseCredit):
 *   { reference|narration, amount, sender_account_name, sender_account_number, sender_bank_code, sender_bank_name, id }
 * On match (name ≥ 0.85 vs the verified legal name): PayoutDestination created, first payout held an hour (new-bank-hold.ts), ₦50 returned
 * less the bank transfer charge (every return from here is the credit less that charge: Cleer never pays to send it).
 * On mismatch: returned the same way, user told to use an account in their own name.
 */
export const handler: LambdaFunctionURLHandler = async (req) => {
  const raw = req.isBase64Encoded ? Buffer.from(req.body ?? '', 'base64').toString('utf8') : (req.body ?? '');
  if (!verify(req.headers['verif-hash'] ?? req.headers['x-signature'] ?? '', raw)) return { statusCode: 401, body: 'bad signature' };
  let c: ReturnType<typeof parseCredit>;
  try { c = parseCredit(JSON.parse(raw)); } catch { return { statusCode: 400, body: 'bad payload' }; }
  if (!c.id || !Number.isFinite(c.amount) || c.amount <= 0) {
    return { statusCode: 400, body: 'invalid credit' };
  }
  const ref = (c.narration.match(/CLR-[A-Z0-9]{4}/i)?.[0] ?? '').toUpperCase();
  const refundReference = `CLRV-REF-${c.id}`.slice(0, 50);
  const refundOnly = async (reason: string, userId?: string) => {
    const refundRef = await refund(c, reason, refundReference, userId);
    return refundRef
      ? { statusCode: 200, body: 'refund submitted' }
      : { statusCode: 502, body: 'refund unavailable' };
  };
  if (!ref) {
    logger.warn('credit without reference', { id: c.id });
    return refundOnly('NO_REFERENCE');
  }

  const { data } = await client.models.BankCheck.bankCheckByReference({ reference: ref });
  const bc = data[0];
  if (bc?.refundRef === refundReference) return { statusCode: 200, body: 'already processed' };
  if (!bc || bc.status !== 'PENDING') return refundOnly('UNKNOWN_REFERENCE');
  if (Date.parse(bc.expiresAt) <= Date.now()) return refundOnly('EXPIRED_REFERENCE', bc.userId);
  if (c.amount !== RULES.diaspora.bankCheckAmount) {
    // Any other amount goes back (less the bank charge, as every return from here) and the person is told what came
    // in, so they can send the right amount on a new check. The check itself stays open.
    const refundRef = await refund(c, 'WRONG_AMOUNT', refundReference, bc.userId);
    if (!refundRef) return { statusCode: 502, body: 'refund unavailable' };
    await client.models.BankCheck.update({ id: bc.id, outcome: 'WRONG_AMOUNT', receivedAmount: c.amount, refundRef } as any);
    await createActivityRecord(client, bc.userId, 'PAYMENT', 'Wrong amount for your bank check',
      `We received ${plainMoney(c.amount, 'NGN')}, not ${plainMoney(RULES.diaspora.bankCheckAmount, 'NGN')}. ${returnText(c.amount)} Start the bank check again and send exactly ${plainMoney(RULES.diaspora.bankCheckAmount, 'NGN')}.`);
    return { statusCode: 200, body: 'refund submitted' };
  }

  const { data: user } = await client.models.User.get({ id: bc.userId });
  if (!user?.nameLocked) return refundOnly('ID_NOT_VERIFIED', bc.userId);
  const legal = `${user.legalFirstName ?? ''} ${user.legalLastName ?? ''}`.trim();
  const score = nameMatchScore(legal, c.senderName);
  const last4 = c.senderAccount.slice(-4);
  // Which answer the person sees (shared/bank-check-outcome.ts). A business account is refused even when it carries
  // their name: personal sign-up needs a personal account.
  const outcome = bankNameOutcome(user.legalFirstName ?? '', user.legalLastName ?? '', c.senderName, score >= RULES.payouts.nameMatchMin);
  const accepted = outcome === 'MATCHED' || outcome === 'CLOSE_MATCH';
  const refundRef = await refund(c, accepted ? 'BANK_CHECK_OK' : outcome === 'BUSINESS' ? 'BUSINESS_ACCOUNT' : 'NAME_MISMATCH', refundReference, user.id);
  if (!refundRef) return { statusCode: 502, body: 'refund unavailable' };

  if (outcome === 'BUSINESS') {
    await client.models.BankCheck.update({ id: bc.id, status: 'MISMATCH', outcome, senderAccountName: c.senderName, senderAccountLast4: last4, nameScore: score, refundRef, bankName: c.senderBankName } as any);
    await createActivityRecord(client, user.id, 'PAYMENT', 'That’s a business account', `${returnText(c.amount)} Personal sign-up needs a personal account in your own name. You can verify your business with CAC later.`);
    return { statusCode: 200, body: 'ok' };
  }
  if (outcome === 'SURNAME_CHANGED') {
    // Kept for a person at Cleer: the account is added only once they accept the proof (admin-action bankCheck.decideName).
    await client.models.BankCheck.update({ id: bc.id, status: 'REVIEW', outcome, senderAccountName: c.senderName, senderAccountLast4: last4, nameScore: score, refundRef,
      bankName: c.senderBankName, senderAccountNumber: c.senderAccount, senderBankCode: c.senderBankCode } as any);
    await createActivityRecord(client, user.id, 'PAYMENT', 'Your surname is different at the bank', `Your first name matches, but the surname on ${c.senderBankName} ••${last4} doesn’t. If you changed it after marriage or by deed poll, open the bank check and upload proof for a person at Cleer to review. ${returnText(c.amount)}`);
    return { statusCode: 200, body: 'ok' };
  }

  if (accepted) {
    const key = { accountNumber: c.senderAccount, bankCode: c.senderBankCode };
    const existing = await client.models.PayoutDestination.get(key);
    if (existing.errors?.length) {
      logger.error('BANK_CHECK_DESTINATION_LOOKUP_FAILED', { id: bc.id });
      return { statusCode: 503, body: 'payout bank unavailable' };
    }
    if (existing.data && existing.data.userId !== user.id) {
      // Another Cleer account already holds this bank account: it is never reassigned from here.
      logger.warn('BANK_CHECK_ACCOUNT_IN_USE', { id: bc.id });
      await client.models.BankCheck.update({ id: bc.id, status: 'MISMATCH', outcome: 'ACCOUNT_IN_USE', senderAccountName: c.senderName, senderAccountLast4: last4, nameScore: score, refundRef, bankName: c.senderBankName } as any);
      await createActivityRecord(client, user.id, 'PAYMENT', 'That account is already in use', `${c.senderBankName} ••${last4} is already linked to another Cleer account, so it was not added as your payout bank. ${returnText(c.amount)} Use a different account in your name, or contact support.`);
      return { statusCode: 200, body: 'ok' };
    }
    let dest = existing.data;
    if (!dest) {
      const created = await client.models.PayoutDestination.create({
        userId: user.id, accountName: c.senderName, ...key, bankName: c.senderBankName,
        currency: 'NGN',
      });
      if (created.errors?.length || !created.data) {
        // The check stays pending, so a repeat of this credit (its refund is idempotent) can finish it.
        logger.error('BANK_CHECK_DESTINATION_FAILED', { id: bc.id });
        return { statusCode: 503, body: 'payout bank unavailable' };
      }
      dest = created.data;
    }
    await client.models.BankCheck.update({ id: bc.id, status: 'MATCHED', outcome, senderAccountName: c.senderName, senderAccountLast4: last4, nameScore: score, refundRef, payoutDestinationId: `${dest.accountNumber}:${dest.bankCode}`, bankName: c.senderBankName } as any);
    await holdForNewBank(client, user.id);
    await createActivityRecord(client, user.id, 'PAYMENT', 'Bank confirmed', `${c.senderBankName} ••${last4} is now your payout bank. ${returnText(c.amount)}`);
  } else {
    await client.models.BankCheck.update({ id: bc.id, status: 'MISMATCH', outcome: 'NOT_YOURS', senderAccountName: c.senderName, senderAccountLast4: last4, nameScore: score, refundRef } as any);
    await createActivityRecord(client, user.id, 'PAYMENT', 'That account isn’t in your name', `${returnText(c.amount)} Send it from a Nigerian account in your own name.`);
  }
  return { statusCode: 200, body: 'ok' };
};

/** What goes back for a credit: the amount less the bank transfer charge. Cleer never pays to send it. */
function returnOf(amount: number): { sent: number; cost: number } {
  const cost = payoutSendCost(amount);
  const sent = Math.round((amount - cost) * 100) / 100;
  return sent > 0 ? { sent, cost } : { sent: 0, cost: amount };
}

/** The sentence telling the person what comes back from the money they sent for the check. */
function returnText(amount: number): string {
  const { sent, cost } = returnOf(amount);
  if (!(sent > 0)) return `The bank check is complete. The ${plainMoney(amount, 'NGN')} you sent covered the bank transfer charge, so nothing is sent back.`;
  if (!(cost > 0)) return `Your ${plainMoney(amount, 'NGN')} is on its way back to your bank account.`;
  return `${plainMoney(sent, 'NGN')} is on its way back to your bank account: the ${plainMoney(amount, 'NGN')} you sent less the ${plainMoney(cost, 'NGN')} bank transfer charge.`;
}

function parseCredit(j: any) {
  const d = j.data ?? j;
  return {
    id: String(d.id ?? d.flw_ref ?? d.sessionId ?? ''),
    amount: Number(d.amount ?? d.settledAmount ?? 0),
    narration: String(d.narration ?? d.reference ?? d.tranRemarks ?? ''),
    senderName: String(d.sender_account_name ?? d.originator_name ?? d.sourceAccountName ?? '').trim(),
    senderAccount: String(d.sender_account_number ?? d.originator_account_number ?? d.sourceAccountNumber ?? ''),
    senderBankCode: String(d.sender_bank_code ?? d.originator_bank_code ?? d.sourceBankCode ?? ''),
    senderBankName: String(d.sender_bank_name ?? d.originator_bank_name ?? d.sourceBankName ?? ''),
  };
}

function verify(sig: string, raw: string) {
  const secret = env.BANK_CHECK_WEBHOOK_SECRET;
  if (!secret) return false;
  const same = (a: string, b: string) => a.length === b.length && timingSafeEqual(Buffer.from(a), Buffer.from(b));
  if (same(sig, secret)) return true; // Flutterwave "verif-hash" style
  const mac = createHmac('sha512', secret).update(raw).digest('hex');
  return same(sig, mac);
}

/**
 * Sends the money back to the sender's account. Idempotent on the inbound credit id.
 * The return is recorded as a Payout row under the BANK_CHECK ledger (shared/side-ledger.ts) before it is sent, with the
 * reference as its id: a repeat of this credit finds the row and never sends again, and the transfer's outcome is
 * followed like any payout's (the transfer webhook, and process-payouts asking the provider). A return that fails gets
 * a staff case and the person is told. Returns null, leaving the check pending, when the return could not be recorded
 * or the provider did not clearly take it; a repeat of the credit then finishes the check without sending again.
 */
async function refund(c: ReturnType<typeof parseCredit>, reason: string, reference: string, userId?: string): Promise<string | null> {
  if (!c.senderAccount || !c.senderBankCode || !(c.amount > 0)) return null;
  const { sent, cost } = returnOf(c.amount);
  // The bank charge uses up the whole credit: nothing is left to send, and the credit is done.
  if (!(sent > 0)) { logger.info('BANK_CHECK_NOTHING_TO_RETURN', { id: c.id, reason }); return reference; }
  const narration = `Cleer bank check refund (${reason})`;
  const created = await client.models.Payout.create({
    id: reference, reference, agreementId: BANK_CHECK_LEDGER, amount: sent, fee: cost, currency: 'NGN', status: 'PENDING',
    // Only staff and the person it is for read it; it is not a sale, so it stays out of statements and books.
    participants: [], ...(userId ? { payeeId: userId } : {}),
    recipientAccountNumber: c.senderAccount, recipientBankCode: c.senderBankCode, narration, lastUpdatedBy: 'SYSTEM:BANK_CHECK',
  } as any).catch((error: unknown) => ({ data: null, errors: [error] }));
  if (created.errors?.length || !created.data) {
    const { data: earlier } = await client.models.Payout.get({ id: reference });
    if (earlier) return reference; // this credit's return was recorded by an earlier delivery: never sent twice
    logger.error('BANK_CHECK_REFUND_NOT_RECORDED', { id: c.id, reason });
    return null;
  }
  try {
    const res = await fetch(`${getBaseUrl(env.AMPLIFY_DATA_BUSINESS_ENV!)}/direct-transfers`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${await tokenFromProcessEnv()}`, 'Content-Type': 'application/json', 'X-Idempotency-Key': reference },
      body: JSON.stringify({ action: 'instant', type: 'bank', reference, narration, payment_instruction: {
        source_currency: 'NGN', destination_currency: 'NGN', amount: { applies_to: 'destination_currency', value: sent },
        recipient: { bank: { account_number: c.senderAccount, code: c.senderBankCode } },
      } }),
      signal: AbortSignal.timeout(RETURN_TRANSFER_TIMEOUT_MS),
    });
    const body: any = await res.json().catch(() => null);
    if (!res.ok || body?.status === 'failed') {
      if (isDefiniteFailure(res.status, body)) {
        logger.error('refund failed', { status: res.status, reason, id: c.id });
        await settleMoneyFailure(client, 'Payout', reference, 'FAILED', `[${body?.error?.code ?? res.status}] ${body?.error?.message ?? body?.message ?? 'Bank check return refused'}`, 'SYSTEM:BANK_CHECK');
      } else logger.error('PAYOUT_AMBIGUOUS', { reference, httpStatus: res.status }); // may have gone: looked up by its reference
      return null;
    }
    if (typeof body?.data?.id === 'string') {
      await moneyUpdate(client, 'Payout', { id: reference, flutterwaveId: body.data.id }, { status: { eq: 'PENDING' },
        or: [{ flutterwaveId: { attributeExists: false } }, { flutterwaveId: { attributeType: '_null' } }] })
        .catch((error: unknown) => logger.error('PAYOUT_ID_NOT_SAVED', { reference, error }));
    }
    return reference;
  } catch (e: any) {
    // No answer (a timeout included): the row is recorded and pending, so it is looked up by its reference, never sent again.
    logger.error('PAYOUT_AMBIGUOUS', { reference, e: e?.message, timedOut: e?.name === 'TimeoutError' });
    return null;
  }
}
