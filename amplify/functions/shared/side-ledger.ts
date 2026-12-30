import { INSURANCE_LEDGER, isInsurancePayout } from './insurance-payout';

/**
 * Payouts with no deal behind them, each filed under its own ledger in place of a deal id:
 * - INSURANCE: courier insurance paid on to a seller (insurance-payout.ts);
 * - BANK_CHECK: the money sent back from a bank check (bank-check-webhook), including credits we could not match.
 * They are sent and followed like any payout (the transfer webhook, process-payouts refreshSentOutflows), but no deal
 * moves on when one settles, the deal ledger check leaves them out, and nothing retries one that fails: a person does.
 */
export const BANK_CHECK_LEDGER = 'BANK_CHECK';
export const SIDE_LEDGERS = [INSURANCE_LEDGER, BANK_CHECK_LEDGER];
export const isSideLedgerPayout = (p: { id?: string | null; agreementId?: string | null } | null | undefined) =>
  isInsurancePayout(p) || (!!p && p.agreementId === BANK_CHECK_LEDGER);
