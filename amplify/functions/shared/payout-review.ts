import { createHash } from 'node:crypto';

/** Spec (money safety): payouts above ₦500,000 wait for an ops check before sending. Configurable per environment. */
export const DEFAULT_PAYOUT_REVIEW_NGN = 500_000;
export const payoutReviewThreshold = (source: NodeJS.ProcessEnv = process.env) => {
  const n = Number(source.PAYOUT_REVIEW_THRESHOLD_NGN);
  return Number.isFinite(n) && n > 0 ? n : DEFAULT_PAYOUT_REVIEW_NGN;
};
/**
 * One review per payout and per bank account: ops approve sending this money to this account. A seller who moves the
 * payout to another account afterwards gets a new review, so an approval never carries over to an account nobody
 * checked. The account is named by a short hash, not its number.
 */
export const payoutReviewId = (entityType: string, entityId: string, account?: PayoutAccount | null) =>
  account?.accountNumber ? `payout-review-${entityType}-${entityId}-${accountTag(account)}` : `payout-review-${entityType}-${entityId}`;
type PayoutAccount = { accountNumber?: string | null; bankCode?: string | null; bankName?: string | null };
const accountTag = (a: PayoutAccount) => createHash('sha256').update(`${a.bankCode ?? ''}|${a.accountNumber}`).digest('hex').slice(0, 16);

/**
 * PROCEED for small payouts and for large ones whose review case has been RESOLVED by ops.
 * Otherwise opens one case (idempotent by id) and returns WAIT; the sweep simply tries again later.
 * Ops clears it with the existing exception.update action (status RESOLVED).
 */
export async function payoutReviewGate(client: any, p: { entityType: string; entityId: string; agreementId: string; amount: number; userId?: string | null; account?: PayoutAccount | null }, threshold = payoutReviewThreshold()): Promise<'PROCEED' | 'WAIT'> {
  if (!Number.isFinite(p.amount) || p.amount < threshold) return 'PROCEED';
  const id = payoutReviewId(p.entityType, p.entityId, p.account);
  const to = p.account?.accountNumber ? ` to ${p.account.bankName || p.account.bankCode || 'bank'} ••${String(p.account.accountNumber).slice(-4)}` : '';
  const existing = await client.models.ExceptionCase.get({ id });
  if (existing.errors?.length) return 'WAIT'; // cannot tell: never send
  if (existing.data) return existing.data.status === 'RESOLVED' ? 'PROCEED' : 'WAIT';
  const created = await client.models.ExceptionCase.create({ id, kind: 'OTHER', severity: 'HIGH', status: 'OPEN', agreementId: p.agreementId, userId: p.userId ?? undefined,
    summary: `Payout of ₦${p.amount.toLocaleString('en-NG')}${to} needs an ops check before it is sent`,
    suggestedAction: 'Confirm the deal is genuine and the bank account matches the verified seller, then mark this case Resolved. The payout sends on the next sweep.',
    createdAt: new Date().toISOString() });
  if (created.errors?.length && !(await client.models.ExceptionCase.get({ id })).data) return 'WAIT';
  return 'WAIT';
}
