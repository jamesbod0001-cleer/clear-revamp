import { sweepPendingCollections } from '../shared/pending-collection-sweep';
import { EXPIRED_CHECKOUT_ACTOR } from '../shared/checkout-attempt-policy';
import { heldClaimedFor, paidFromHeld } from '../shared/held-rider-fee';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/reconcile-ledger';
import type { Schema } from '../../data/resource';
import { Logger } from '@aws-lambda-powertools/logger';
import { getAccessToken } from '../shared/flutterwave.client';
import { verifyAgreementFunding } from '../shared/funding-check';
import { createFundingDeps } from '../shared/funding-deps';
import { ledgerMismatch, stuckItems } from '../shared/ledger';
import { refreshOutflow } from '../shared/outflow-refresh';
import { refreshCollection } from '../shared/collection-refresh';
import { listAll } from '../shared/list-all';

const logger = new Logger({ serviceName: 'reconcile-ledger' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const LOOKBACK_MS = 3 * 86_400_000;
const STUCK_AFTER_MS = 6 * 3_600_000;

async function raise(agreementId: string, summary: string, suggestedAction: string) {
  const open = await listAll<any>(nextToken => client.models.ExceptionCase.list({ filter: { agreementId: { eq: agreementId }, kind: { eq: 'PAYOUT_FAILED' }, status: { ne: 'RESOLVED' }, summary: { eq: summary } }, nextToken }));
  if (open.length) return;
  await client.models.ExceptionCase.create({ kind: 'PAYOUT_FAILED', severity: 'HIGH', status: 'OPEN', agreementId, summary, suggestedAction, createdAt: new Date().toISOString() });
}

type DailyReconcileResult = { mismatches: number; stuck: number; collectionFailures: number };
type PendingSweepResult = Awaited<ReturnType<typeof sweepPendingCollections>>;

/** Every day: money out against Flutterwave's charge for each agreement with recent movement, plus stuck items.
 * Called with { mode: 'pendingCollections' } by the 5-minute schedule, it only sweeps recent pending collections. */
export function handler(): Promise<DailyReconcileResult>;
export function handler(event: { mode: 'pendingCollections' }): Promise<PendingSweepResult>;
export function handler(event?: { mode?: string }): Promise<DailyReconcileResult | PendingSweepResult>;
export function handler(event?: { mode?: string }) { return reconcile(event); }

async function reconcile(event?: {mode?:string}): Promise<DailyReconcileResult | PendingSweepResult> {
  const now = Date.now();
  const since = new Date(now - LOOKBACK_MS).toISOString();
  const businessEnv = env.AMPLIFY_DATA_BUSINESS_ENV!;
  const token = await getAccessToken({
    clientId: businessEnv === 'prod' ? env.FLW_PROD_CLIENT_ID! : env.FLW_SANDBOX_CLIENT_ID!,
    clientSecret: businessEnv === 'prod' ? env.FLW_PROD_CLIENT_SECRET! : env.FLW_SANDBOX_CLIENT_SECRET!,
    businessEnv,
  });
  if(event?.mode==='pendingCollections') return sweepPendingCollections(client,id=>refreshCollection(client,id,token,businessEnv),now);
  const deps = createFundingDeps(client, token, businessEnv);
  // Every pending row, and rows of any other status created since the lookback: by index, never the whole table.
  const recent = async (model: 'Transaction' | 'Payout' | 'Refund', statuses: string[]) => {
    const query = model === 'Transaction' ? 'transactionsByStatusAndDate' : model === 'Payout' ? 'payoutsByStatus' : 'refundsByStatus';
    const pages = await Promise.all(statuses.map(status => listAll<any>(nextToken => (client.models as any)[model][query](
      status === 'PENDING' ? { status } : { status, createdAt: { ge: since } }, { nextToken }))));
    return [...new Map(pages.flat().map(r => [r.id, r])).values()];
  };
  const collections = await recent('Transaction', ['PENDING', 'SUCCESSFUL', 'FAILED', 'CANCELLED']);
  let collectionFailures = 0;
  for (const tx of collections) {
    if (!['PENDING', 'SUCCESSFUL'].includes(tx.status) && tx.lastUpdatedBy !== EXPIRED_CHECKOUT_ACTOR) continue;
    try { await refreshCollection(client, tx.id, token, businessEnv); }
    catch (error) { collectionFailures++; logger.error('RECONCILE_CHECK_FAILED', { transactionId: tx.id, error }); }
  }
  const payouts = await recent('Payout', ['PENDING', 'SUCCESSFUL', 'FAILED']);
  const refunds = await recent('Refund', ['PENDING', 'SUCCESSFUL', 'FAILED']);

  for (const [kind, rows] of [['Payout', payouts], ['Refund', refunds]] as const) {
    for (const row of rows) if (['PENDING', 'SUCCESSFUL'].includes(row.status)) {
      try { await refreshOutflow(client, kind, row.id, token, businessEnv); }
      catch (error) { logger.error('RECONCILE_CHECK_FAILED', { agreementId: row.agreementId, id: row.id, error }); }
    }
  }
  let mismatches = 0;
  for (const id of new Set([...payouts, ...refunds].map((r) => r.agreementId as string))) {
    try {
      const { data: agreement } = await client.models.Agreement.get({ id });
      if (!agreement) { mismatches++; logger.error('RECONCILE_MISMATCH', { agreementId: id, reason: 'AGREEMENT_MISSING' }); continue; }
      const fromHeld = paidFromHeld(agreement);
      const source = fromHeld && agreement.deliveryParentAgreementId
        ? (await client.models.Agreement.get({ id: agreement.deliveryParentAgreementId })).data
        : agreement;
      const backing = source && (!fromHeld || heldClaimedFor(source, agreement))
        ? await verifyAgreementFunding(source as any, deps)
        : null;
      const charged = backing?.ok ? (fromHeld ? Math.min(agreement.amount, backing.charge.amount as number) : backing.charge.amount as number) : null;
      const allPayouts = await listAll<any>((nextToken) => client.models.Payout.payoutsByAgreement({ agreementId: id }, { nextToken }));
      const allRefunds = await listAll<any>((nextToken) => client.models.Refund.refundsByAgreement({ agreementId: id }, { nextToken }));
      const problem = ledgerMismatch(charged, allPayouts, allRefunds);
      if (problem) {
        mismatches++;
        logger.error('RECONCILE_MISMATCH', { agreementId: id, reason: problem });
        const held = await client.models.Agreement.update({ id, payoutHold: true, payoutHoldReason: 'LEDGER_MISMATCH', lastUpdatedBy: 'RECONCILE_LEDGER' });
        if (held.errors?.length) throw new Error('Reconciliation hold failed');
        await raise(id, `Ledger mismatch: ${problem}`, 'Check Flutterwave for this agreement and stop further payouts until explained');
      }
    } catch (error) {
      logger.error('RECONCILE_CHECK_FAILED', { agreementId: id, error });
    }
  }

  const pendingPayouts = await listAll<any>(nextToken => client.models.Payout.payoutsByStatus({ status: 'PENDING' }, { nextToken }));
  const pendingRefunds = await listAll<any>(nextToken => client.models.Refund.refundsByStatus({ status: 'PENDING' }, { nextToken }));
  const stuck = [...stuckItems(pendingPayouts, now, STUCK_AFTER_MS), ...stuckItems(pendingRefunds, now, STUCK_AFTER_MS)];
  for (const item of stuck) {
    logger.error('RECONCILE_STUCK', { agreementId: item.agreementId, id: item.id });
    await raise(item.agreementId, `Stuck for over 6 hours: ${item.reference ?? item.id}`, 'Check the outcome in Flutterwave, then set the record to match');
  }
  logger.info('Reconciliation finished', { payouts: payouts.length, refunds: refunds.length, mismatches, stuck: stuck.length });
  return { mismatches, stuck: stuck.length, collectionFailures };
}
