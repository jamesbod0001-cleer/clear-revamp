import { createHash } from 'node:crypto';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/backfill-money-status';
import type { Schema } from '../../data/resource';
import { logStatusChange, logger } from '../shared/status.utils';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const CONFIRMATION = 'I understand these are snapshots, not historical events';
const MONEY_MODELS = ['Transaction', 'Payout', 'Refund'] as const;
type MoneyModel = typeof MONEY_MODELS[number];

async function listPage(model: MoneyModel, nextToken: string | null, limit: number): Promise<any> {
  switch (model) {
    case 'Transaction': return client.models.Transaction.list({ nextToken, limit });
    case 'Payout': return client.models.Payout.list({ nextToken, limit });
    case 'Refund': return client.models.Refund.list({ nextToken, limit });
  }
}

export const handler = async (event: any) => {
  const model = event?.model as MoneyModel;
  if (!MONEY_MODELS.includes(model)) throw new Error('Specify model as Transaction, Payout, or Refund');

  const apply = event?.apply === true;
  if (apply && event?.confirmation !== CONFIRMATION) {
    throw new Error(`Applying legacy snapshots requires confirmation: "${CONFIRMATION}"`);
  }
  const limit = event?.limit ?? 50;
  if (!Number.isInteger(limit) || limit < 1 || limit > 100) throw new Error('Page limit must be an integer from 1 to 100');
  const startToken = typeof event.nextToken === 'string' ? event.nextToken : null;
  const page = await listPage(model, startToken, limit);
  if (page.errors?.length) throw new Error(`${model} page lookup failed`);

  const agreementParticipants = new Map<string, string[]>();
  const summary = { scanned: 0, eligible: 0, skippedNoStatus: 0, snapshotsEnsured: 0 };
  const failures: string[] = [];

  const participantsFor = async (row: any): Promise<string[]> => {
    const own: string[] = [];
    if (Array.isArray(row.participants)) {
      for (const id of row.participants as unknown[]) {
        if (typeof id === 'string' && id.trim()) own.push(id);
      }
    }
    if (own.length) return [...new Set(own)];
    if (typeof row.agreementId !== 'string' || !row.agreementId) throw new Error('Agreement link is missing');
    let participants = agreementParticipants.get(row.agreementId);
    if (!participants) {
      const { data: agreement, errors } = await client.models.Agreement.get({ id: row.agreementId });
      if (errors?.length || !agreement) throw new Error('Linked agreement could not be read');
      const linkedParticipants: unknown[] = Array.isArray(agreement.participants) ? agreement.participants : [];
      participants = linkedParticipants.filter((id): id is string => typeof id === 'string' && !!id.trim());
      agreementParticipants.set(row.agreementId, participants);
    }
    if (!participants.length) throw new Error('Linked agreement has no participants');
    return participants;
  };

  for (const row of page.data ?? []) {
    summary.scanned++;
    if (typeof row.status !== 'string' || !row.status) {
      summary.skippedNoStatus++;
      continue;
    }
    try {
      const participants = await participantsFor(row);
      summary.eligible++;
      if (apply) {
        if (typeof row.id !== 'string' || !row.id) throw new Error('Money record has no ID');
        const historyId = `LEGACY_SNAPSHOT_${model}_${createHash('sha256').update(row.id).digest('hex').slice(0, 40)}`;
        await logStatusChange(client, row.id, model.toUpperCase() as 'TRANSACTION' | 'PAYOUT' | 'REFUND',
          'LEGACY_SNAPSHOT', null, row.status, 'UNKNOWN_LEGACY', participants, historyId);
        summary.snapshotsEnsured++;
      }
    } catch (error) {
      const message = error instanceof Error ? error.message : 'Unknown backfill error';
      failures.push(`${model}:${row.id ?? 'UNKNOWN'}: ${message}`);
    }
  }

  if (failures.length) {
    logger.error('Legacy money snapshot page incomplete', { model, apply, summary, failures, retryFrom: startToken });
    throw new Error(`Legacy snapshot page incomplete (${failures.length} row(s) failed); retry the same page after fixing the reported rows`);
  }
  return {
    model,
    apply,
    summary,
    nextToken: page.nextToken ?? null,
    complete: !page.nextToken,
    historyMeaning: 'Current-state snapshot only; prior transition time and actor are unknown',
  };
};
