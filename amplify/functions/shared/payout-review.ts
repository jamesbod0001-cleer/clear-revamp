/** Spec (money safety): payouts above ₦500,000 wait for an ops check before sending. Configurable per environment. */
export const DEFAULT_PAYOUT_REVIEW_NGN = 500_000;
export const payoutReviewThreshold = (source: NodeJS.ProcessEnv = process.env) => {
  const n = Number(source.PAYOUT_REVIEW_THRESHOLD_NGN);
  return Number.isFinite(n) && n > 0 ? n : DEFAULT_PAYOUT_REVIEW_NGN;
};
export const payoutReviewId = (entityType: string, entityId: string) => `payout-review-${entityType}-${entityId}`;

/**
 * PROCEED for small payouts and for large ones whose review case has been RESOLVED by ops.
 * Otherwise opens one case (idempotent by id) and returns WAIT; the sweep simply tries again later.
 * Ops clears it with the existing exception.update action (status RESOLVED).
 */
export async function payoutReviewGate(client: any, p: { entityType: string; entityId: string; agreementId: string; amount: number; userId?: string | null }, threshold = payoutReviewThreshold()): Promise<'PROCEED' | 'WAIT'> {
  if (!Number.isFinite(p.amount) || p.amount < threshold) return 'PROCEED';
  const id = payoutReviewId(p.entityType, p.entityId);
  const existing = await client.models.ExceptionCase.get({ id });
  if (existing.errors?.length) return 'WAIT'; // cannot tell: never send
  if (existing.data) return existing.data.status === 'RESOLVED' ? 'PROCEED' : 'WAIT';
  const created = await client.models.ExceptionCase.create({ id, kind: 'OTHER', severity: 'HIGH', status: 'OPEN', agreementId: p.agreementId, userId: p.userId ?? undefined,
    summary: `Payout of ₦${p.amount.toLocaleString('en-NG')} needs an ops check before it is sent`,
    suggestedAction: 'Confirm the deal is genuine and the bank account matches the verified seller, then mark this case Resolved. The payout sends on the next sweep.',
    createdAt: new Date().toISOString() });
  if (created.errors?.length && !(await client.models.ExceptionCase.get({ id })).data) return 'WAIT';
  return 'WAIT';
}
