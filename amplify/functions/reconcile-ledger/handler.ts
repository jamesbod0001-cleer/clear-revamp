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
import { SIDE_LEDGERS } from '../shared/side-ledger';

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

type DailyReconcileResult = { mismatches: number; stuck: number; collectionFailures: number; handedOn: Phase | null };
type PendingSweepResult = Awaited<ReturnType<typeof sweepPendingCollections>>;
/** Money out first: a payout or refund left unchecked is the costlier miss, and collections are also swept every 5 minutes. */
const PHASES = ['outflows', 'ledger', 'collections'] as const;
type Phase = typeof PHASES[number];
/** A run that is handed on: where it stopped, and the lookback date of the run that started it. */
type Resume = { mode: 'resume'; phase: Phase; after?: string; since: string; round: number };
type Event = { mode?: string } | Resume;
/** Time kept back from the Lambda limit for the check in hand to finish and the rest to be handed on. */
const SAFETY_MS = 90_000;
/** A run that keeps running out of time is a fault to look at, not something to hand on forever. */
const MAX_ROUNDS = 8;

/** Every day: money out against Flutterwave's charge for each agreement with recent movement, plus stuck items.
 * Called with { mode: 'pendingCollections' } by the 5-minute schedule, it only sweeps recent pending collections.
 * Payouts and refunds are checked first. Each part stops before the Lambda's time runs out and the run hands the rest
 * on to a fresh invocation of itself, so growth in volume delays the tail instead of cutting off what comes last. */
export function handler(): Promise<DailyReconcileResult>;
export function handler(event: { mode: 'pendingCollections' }, context?: { getRemainingTimeInMillis?: () => number }): Promise<PendingSweepResult>;
export function handler(event?: Event, context?: { getRemainingTimeInMillis?: () => number }): Promise<DailyReconcileResult | PendingSweepResult>;
export function handler(event?: Event, context?: { getRemainingTimeInMillis?: () => number }) { return reconcile(event, context); }

/** Starts this function again with the rest of the work. Only a run that can't do that is reported as left undone. */
async function handOn(next: Resume) {
  const fn = process.env.AWS_LAMBDA_FUNCTION_NAME;
  if (next.round > MAX_ROUNDS || !fn) { logger.error('RECONCILE_INCOMPLETE', { ...next, why: fn ? 'TOO_MANY_ROUNDS' : 'NO_FUNCTION_NAME' }); return; }
  try {
    const { LambdaClient, InvokeCommand } = await import('@aws-sdk/client-lambda');
    await new LambdaClient({}).send(new InvokeCommand({ FunctionName: fn, InvocationType: 'Event', Payload: Buffer.from(JSON.stringify(next)) }));
    logger.warn('Reconciliation handed on', { ...next });
  } catch (error) {
    logger.error('RECONCILE_INCOMPLETE', { ...next, why: 'HAND_ON_FAILED', error });
  }
}

async function reconcile(event?: Event, context?: { getRemainingTimeInMillis?: () => number }): Promise<DailyReconcileResult | PendingSweepResult> {
  const now = Date.now();
  const deadline = now + (context?.getRemainingTimeInMillis?.() ?? Infinity) - SAFETY_MS;
  const resume = event?.mode === 'resume' ? event as Resume : null;
  const since = resume?.since ?? new Date(now - LOOKBACK_MS).toISOString();
  const businessEnv = env.AMPLIFY_DATA_BUSINESS_ENV!;
  const token = await getAccessToken({
    clientId: businessEnv === 'prod' ? env.FLW_PROD_CLIENT_ID! : env.FLW_SANDBOX_CLIENT_ID!,
    clientSecret: businessEnv === 'prod' ? env.FLW_PROD_CLIENT_SECRET! : env.FLW_SANDBOX_CLIENT_SECRET!,
    businessEnv,
  });
  if(event?.mode==='pendingCollections') return sweepPendingCollections(client,id=>refreshCollection(client,id,token,businessEnv),now);
  const deps = createFundingDeps(client, token, businessEnv);
  // Every pending row, and rows of any other status created since the lookback: by index, never the whole table.
  // Sorted by id, so a run that is handed on can carry on after the last one it finished.
  const recent = async (model: 'Transaction' | 'Payout' | 'Refund', statuses: string[]) => {
    const query = model === 'Transaction' ? 'transactionsByStatusAndDate' : model === 'Payout' ? 'payoutsByStatus' : 'refundsByStatus';
    const pages = await Promise.all(statuses.map(status => listAll<any>(nextToken => (client.models as any)[model][query](
      status === 'PENDING' ? { status } : { status, createdAt: { ge: since } }, { nextToken }))));
    // Plain string order, the same order `each` compares the resume point in.
    return [...new Map(pages.flat().map(r => [r.id, r])).values()].sort((x, y) => (String(x.id) < String(y.id) ? -1 : String(x.id) > String(y.id) ? 1 : 0));
  };
  const startAt = resume ? PHASES.indexOf(resume.phase) : 0;
  const lastDone = new Map<Phase, string | undefined>(PHASES.map(p => [p, resume?.phase === p ? resume.after : undefined]));
  /** Runs `work` on each item after the resume point. Returns false, having handed on, when time ran out. */
  const each = async <T>(phase: Phase, items: T[], keyOf: (item: T) => string, work: (item: T) => Promise<void>) => {
    if (PHASES.indexOf(phase) < startAt) return true;
    const after = resume?.phase === phase ? resume.after : undefined;
    for (const item of items) {
      const key = keyOf(item);
      if (after !== undefined && key <= after) continue;
      if (Date.now() >= deadline) {
        await handOn({ mode: 'resume', phase, after: lastDone.get(phase), since, round: (resume?.round ?? 0) + 1 });
        return false;
      }
      await work(item);
      lastDone.set(phase, key);
    }
    return true;
  };
  const result: DailyReconcileResult = { mismatches: 0, stuck: 0, collectionFailures: 0, handedOn: null };
  const stopped = (phase: Phase) => { result.handedOn = phase; logger.info('Reconciliation stopped for time', { phase }); return result; };

  const payouts = await recent('Payout', ['PENDING', 'SUCCESSFUL', 'FAILED']);
  const refunds = await recent('Refund', ['PENDING', 'SUCCESSFUL', 'FAILED']);
  const outflows = [...payouts.map(row => ['Payout', row] as const), ...refunds.map(row => ['Refund', row] as const)];
  if (!await each('outflows', outflows, ([kind, row]) => `${kind}#${row.id}`, async ([kind, row]) => {
    if (!['PENDING', 'SUCCESSFUL'].includes(row.status)) return;
    try { await refreshOutflow(client, kind, row.id, token, businessEnv); }
    catch (error) { logger.error('RECONCILE_CHECK_FAILED', { agreementId: row.agreementId, id: row.id, error }); }
  })) return stopped('outflows');

  // Stuck items are read after the refresh above, so one the provider has just settled is not reported.
  if (startAt === 0) {
    const pendingPayouts = await listAll<any>(nextToken => client.models.Payout.payoutsByStatus({ status: 'PENDING' }, { nextToken }));
    const pendingRefunds = await listAll<any>(nextToken => client.models.Refund.refundsByStatus({ status: 'PENDING' }, { nextToken }));
    const stuck = [...stuckItems(pendingPayouts, now, STUCK_AFTER_MS), ...stuckItems(pendingRefunds, now, STUCK_AFTER_MS)];
    for (const item of stuck) {
      logger.error('RECONCILE_STUCK', { agreementId: item.agreementId, id: item.id });
      await raise(item.agreementId, `Stuck for over 6 hours: ${item.reference ?? item.id}`, 'Check the outcome in Flutterwave, then set the record to match');
    }
    result.stuck = stuck.length;
  }

  // Insurance payouts and bank-check returns have no deal behind them (shared/side-ledger.ts): not a deal's ledger to check.
  const agreementIds = [...new Set([...payouts, ...refunds].map((r) => r.agreementId as string))].filter(id => !SIDE_LEDGERS.includes(id)).sort();
  if (!await each('ledger', agreementIds, id => id, async (id) => {
    try {
      const { data: agreement } = await client.models.Agreement.get({ id });
      if (!agreement) { result.mismatches++; logger.error('RECONCILE_MISMATCH', { agreementId: id, reason: 'AGREEMENT_MISSING' }); return; }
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
        result.mismatches++;
        logger.error('RECONCILE_MISMATCH', { agreementId: id, reason: problem });
        const held = await client.models.Agreement.update({ id, payoutHold: true, payoutHoldReason: 'LEDGER_MISMATCH', lastUpdatedBy: 'RECONCILE_LEDGER' });
        if (held.errors?.length) throw new Error('Reconciliation hold failed');
        await raise(id, `Ledger mismatch: ${problem}`, 'Check Flutterwave for this agreement and stop further payouts until explained');
      }
    } catch (error) {
      logger.error('RECONCILE_CHECK_FAILED', { agreementId: id, error });
    }
  })) return stopped('ledger');

  const collections = await recent('Transaction', ['PENDING', 'SUCCESSFUL', 'FAILED', 'CANCELLED']);
  if (!await each('collections', collections, tx => tx.id, async (tx) => {
    if (!['PENDING', 'SUCCESSFUL'].includes(tx.status) && tx.lastUpdatedBy !== EXPIRED_CHECKOUT_ACTOR) return;
    try { await refreshCollection(client, tx.id, token, businessEnv); }
    catch (error) { result.collectionFailures++; logger.error('RECONCILE_CHECK_FAILED', { transactionId: tx.id, error }); }
  })) return stopped('collections');

  logger.info('Reconciliation finished', { payouts: payouts.length, refunds: refunds.length, mismatches: result.mismatches, stuck: result.stuck, round: resume?.round ?? 0 });
  return result;
}
