import { fail } from './auth.utils';
import { claimAvaRequest } from './ava-usage';
import { runAvaAgent, validateAvaPrompt, type AgentCompletion } from './ava-agents';

/** Only selected operational fields enter model context. No names, bank data or free-text evidence. */
/**
 * What the operations copilot may read for this staff member, from their own role (checked on the server):
 * payouts/refunds for money staff, open disputes for dispute staff, waiting support chats for support staff.
 * Disputes and chats enter as status and timing only, never the customer's words or names.
 */
export type OpsScope = { money: boolean; disputes: boolean; support: boolean };
export async function avaStaffReview(client: any, actor: string, kind: 'OPERATIONS' | 'RISK', prompt: unknown, completion?: AgentCompletion, scope: OpsScope = { money: true, disputes: false, support: false }) {
  const request = validateAvaPrompt(kind, prompt ?? 'Summarize the current queue and suggest safe next checks.', true);
  await claimAvaRequest(client, `staff:${actor}`);
  const rows = async (model: string, filter: any) => {
    const r = await client.models[model].list({ filter, limit: 75 });
    if (r.errors?.length || !Array.isArray(r.data)) fail('AI_UNAVAILABLE');
    return { records: r.data, truncated: !!r.nextToken };
  };
  const exceptions = await rows('ExceptionCase', { status: { ne: 'RESOLVED' } });
  const riskKinds = new Set(['SUSPICIOUS_LINK', 'DUPLICATE_ACCOUNT', 'LIMIT_BREACH', 'ACCOUNT_TAKEOVER', 'NAME_MISMATCH', 'CHARGEBACK']);
  const signals = exceptions.records.filter((r: any) => kind !== 'RISK' || riskKinds.has(r.kind)).map((r: any) => ({ sourceId: `exception:${r.id}`, kind: r.kind, severity: r.severity, status: r.status, createdAt: r.createdAt }));
  const snapshot: any = { sampledAt: new Date().toISOString(), truncated: exceptions.truncated, signals };
  if (kind === 'OPERATIONS' && scope.money) {
    for (const model of ['Payout', 'Refund']) {
      const result = await rows(model, { or: [{ status: { eq: 'PENDING' } }, { status: { eq: 'FAILED' } }] });
      snapshot[model.toLowerCase()] = result.records.map((r: any) => ({ sourceId: `${model.toLowerCase()}:${r.id}`, status: r.status, amount: r.amount, currency: r.currency, createdAt: r.createdAt }));
      snapshot.truncated ||= result.truncated;
    }
  }
  if (kind === 'OPERATIONS' && scope.disputes) {
    const open: any[] = [];
    for (const status of ['OPEN', 'UNDER_REVIEW']) {
      const r = await client.models.Dispute.listDisputeByStatus({ status }, { limit: 75 });
      if (r.errors?.length) fail('AI_UNAVAILABLE');
      open.push(...r.data ?? []); snapshot.truncated ||= !!r.nextToken;
    }
    const now = Date.now();
    snapshot.disputes = open.map((d: any) => ({ sourceId: `dispute:${d.id}`, reason: String(d.reason ?? '').slice(0, 60), status: d.status, stage: d.stage, priority: d.priority,
      replyOverdue: !!d.respondBy && Date.parse(d.respondBy) < now, decisionOverdue: !!d.decisionOverdueAt && Date.parse(d.decisionOverdueAt) < now, createdAt: d.createdAt }));
  }
  if (kind === 'OPERATIONS' && scope.support) {
    const r = await client.models.SupportThread.supportThreadsByStatus({ status: 'WAITING_HUMAN' }, { limit: 75 });
    if (r.errors?.length) fail('AI_UNAVAILABLE');
    snapshot.supportWaiting = (r.data ?? []).map((t: any) => ({ sourceId: `support:${t.id}`, channel: t.channel ?? 'IN_APP', waitingSince: t.lastInboundAt ?? t.createdAt, assigned: !!t.assignedAdminId, linkedToDeal: !!t.agreementId }));
    snapshot.truncated ||= !!r.nextToken;
  }
  if (kind === 'RISK') {
    const result = await client.models.RiskAssessment.riskAssessmentsByQueue({ queueKey: 'SHADOW_RULES' }, { limit: 25, sortDirection: 'DESC' });
    if (result.errors?.length) fail('AI_UNAVAILABLE');
    snapshot.shadowAssessments = result.data.map((r: any) => ({ sourceId: `assessment:${r.id}`, mode: r.mode, engineVersion: r.engineVersion, priority: r.priority, band: r.band, observedAt: r.createdAt }));
    snapshot.priorityMeaning = 'Rule-based review priority only. No trained model or fraud probability.';
    snapshot.truncated ||= !!result.nextToken;
  }
  const sources = [...(snapshot.shadowAssessments ?? []), ...signals, ...(snapshot.payout ?? []), ...(snapshot.refund ?? []), ...(snapshot.disputes ?? []), ...(snapshot.supportWaiting ?? [])].map((r: any) => r.sourceId);
  // Audit is required before inference; a failed audit must never silently proceed.
  const audit = await client.models.AdminAuditLog.create({ actorId: actor, action: `ava.${kind.toLowerCase()}`, targetType: 'OperationalSnapshot', createdAt: new Date().toISOString() });
  if (audit.errors?.length || !audit.data) fail('AUDIT_FAILED');
  return { ...(await runAvaAgent(request.agent, request.prompt, snapshot, sources, completion)), sampledAt: snapshot.sampledAt, truncated: snapshot.truncated, recordCount: sources.length };
}
