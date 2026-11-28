import { fail } from './auth.utils';
import { claimAvaRequest } from './ava-usage';
import { runAvaAgent, validateAvaPrompt, type AgentCompletion } from './ava-agents';

/** Only selected operational fields enter model context. No names, bank data or free-text evidence. */
export async function avaStaffReview(client: any, actor: string, kind: 'OPERATIONS' | 'RISK', prompt: unknown, completion?: AgentCompletion) {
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
  if (kind === 'OPERATIONS') {
    for (const model of ['Payout', 'Refund']) {
      const result = await rows(model, { or: [{ status: { eq: 'PENDING' } }, { status: { eq: 'FAILED' } }] });
      snapshot[model.toLowerCase()] = result.records.map((r: any) => ({ sourceId: `${model.toLowerCase()}:${r.id}`, status: r.status, amount: r.amount, currency: r.currency, createdAt: r.createdAt }));
      snapshot.truncated ||= result.truncated;
    }
  }
  if (kind === 'RISK') {
    const result = await client.models.RiskAssessment.riskAssessmentsByQueue({ queueKey: 'SHADOW_RULES' }, { limit: 25, sortDirection: 'DESC' });
    if (result.errors?.length) fail('AI_UNAVAILABLE');
    snapshot.shadowAssessments = result.data.map((r: any) => ({ sourceId: `assessment:${r.id}`, mode: r.mode, engineVersion: r.engineVersion, priority: r.priority, band: r.band, observedAt: r.createdAt }));
    snapshot.priorityMeaning = 'Rule-based review priority only. No trained model or fraud probability.';
    snapshot.truncated ||= !!result.nextToken;
  }
  const sources = [...(snapshot.shadowAssessments ?? []), ...signals, ...(snapshot.payout ?? []), ...(snapshot.refund ?? [])].map((r: any) => r.sourceId);
  // Audit is required before inference; a failed audit must never silently proceed.
  const audit = await client.models.AdminAuditLog.create({ actorId: actor, action: `ava.${kind.toLowerCase()}`, targetType: 'OperationalSnapshot', createdAt: new Date().toISOString() });
  if (audit.errors?.length || !audit.data) fail('AUDIT_FAILED');
  return { ...(await runAvaAgent(request.agent, request.prompt, snapshot, sources, completion)), sampledAt: snapshot.sampledAt, truncated: snapshot.truncated, recordCount: sources.length };
}
