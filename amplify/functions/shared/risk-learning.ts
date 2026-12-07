import { createHash } from 'node:crypto';
import { fail } from './auth.utils';
export const RISK_ENGINE_VERSION = 'shadow-rules-v1';
export const RISK_KINDS = new Set(['ACCOUNT_TAKEOVER', 'IDENTITY_LIVENESS_FAILED', 'DUPLICATE_ACCOUNT', 'LIMIT_BREACH', 'NAME_MISMATCH', 'SUSPICIOUS_LINK', 'CHARGEBACK']);
const weights: Record<string, number> = { ACCOUNT_TAKEOVER: 45, IDENTITY_LIVENESS_FAILED: 35, DUPLICATE_ACCOUNT: 25, LIMIT_BREACH: 20, NAME_MISMATCH: 15, SUSPICIOUS_LINK: 20, CHARGEBACK: 30 };
const hash = (value: string) => createHash('sha256').update(value).digest('hex');
export const riskResolutionHash = (row: any) => hash(JSON.stringify({ id: row.id, status: row.status, kind: row.kind, resolution: row.resolution ?? '', userId: row.userId ?? '', agreementId: row.agreementId ?? '' }));
const parse = (v: any) => typeof v === 'string' ? JSON.parse(v) : v;
const latest = (rows: any[]) => [...rows].sort((a, b) => String(b.createdAt).localeCompare(String(a.createdAt)) || String(b.id).localeCompare(String(a.id)))[0];

/** Priority for human review, never a fraud probability or authorization decision. */
export function scoreRiskCase(row: any, now = Date.now()) {
  if (!row?.id || !RISK_KINDS.has(row.kind)) fail('INVALID_RISK_CASE');
  const features = { kind: row.kind, severity: ['LOW', 'MEDIUM', 'HIGH'].includes(row.severity) ? row.severity : 'UNKNOWN', status: row.status,
    ageHours: Number.isFinite(Date.parse(row.createdAt)) ? Math.max(0, Math.floor((now - Date.parse(row.createdAt)) / 3600000)) : null };
  const reasons = [{ code: row.kind, points: weights[row.kind], explanation: 'Existing case signal; not confirmation of fraud.' }];
  if (features.severity === 'HIGH') reasons.push({ code: 'HIGH_SEVERITY', points: 15, explanation: 'High-severity cases are reviewed earlier.' });
  if (features.ageHours !== null && features.ageHours >= 48 && row.status !== 'RESOLVED') reasons.push({ code: 'REVIEW_OVERDUE', points: 5, explanation: 'Review queue age only; this is not evidence of fraud.' });
  const priority = Math.min(100, reasons.reduce((sum, r) => sum + r.points, 0));
  return { mode: 'SHADOW_RULES', engineVersion: RISK_ENGINE_VERSION, priority, band: priority >= 60 ? 'HIGH' : priority >= 30 ? 'MEDIUM' : 'LOW', features, reasons };
}
async function get(client: any, model: string, id: unknown) {
  if (typeof id !== 'string' || !id || id.length > 200) fail('INVALID_REQUEST');
  const r = await client.models[model].get({ id });
  if (r.errors?.length) fail('RISK_UNAVAILABLE');
  if (!r.data) fail('NOT_FOUND');
  return r.data;
}
async function write(client: any, model: string, data: any) {
  const { createdAt, ...facts } = data;
  const id = hash(JSON.stringify(facts));
  const old = await client.models[model].get({ id });
  if (old.errors?.length) fail('RISK_UNAVAILABLE');
  if (old.data) return old.data;
  const r = await client.models[model].create({ ...data, id });
  if (r.data && !r.errors?.length) return r.data;
  const concurrent = await client.models[model].get({ id });
  if (concurrent.data && !concurrent.errors?.length) return concurrent.data;
  fail('RISK_UNAVAILABLE', 'The review record could not be saved. Please retry.');
}

function ownCase(row: any, staffId: string, linkedCustomerId?: string | null) {
  if (row.userId && [staffId, linkedCustomerId].includes(row.userId)) fail('LINKED_ACCOUNT', 'Another employee must review this case.');
}
export async function assessRiskCase(client: any, exceptionId: unknown, now = new Date()) {
  const row = await get(client, 'ExceptionCase', exceptionId);
  const result = scoreRiskCase(row, now.getTime());
  // Every snapshot is immutable and retains its as-of features, rather than recalculating after outcome.
  const sourceHash = hash(JSON.stringify({ kind: row.kind, severity: row.severity, status: row.status, createdAt: row.createdAt }));
  const id = hash(`${RISK_ENGINE_VERSION}:${row.id}:${sourceHash}:${now.toISOString().slice(0, 10)}`);
  const existing = await client.models.RiskAssessment.get({ id });
  if (existing.errors?.length) fail('RISK_UNAVAILABLE');
  if (existing.data) return existing.data;
  const record = { id, sourceExceptionId: row.id, queueKey: 'SHADOW_RULES', groupKey: hash(`risk-group:${row.userId ?? row.agreementId ?? row.id}`), sourceHash, ...result, createdAt: now.toISOString() };
  // a.json() fields go to AppSync as AWSJSON strings; objects are refused, which left RiskAssessment empty.
  const stored = { ...record, features: JSON.stringify(result.features), reasons: JSON.stringify(result.reasons) };
  const created = await client.models.RiskAssessment.create(stored);
  if (created.data && !created.errors?.length) return created.data;
  const concurrent = await client.models.RiskAssessment.get({ id });
  if (concurrent.data && !concurrent.errors?.length) return concurrent.data;
  fail('RISK_UNAVAILABLE');
}
export async function labelRiskOutcome(client: any, staffId: string, p: any, linkedCustomerId?: string | null) {
  const assessment = await get(client, 'RiskAssessment', p.assessmentId);
  const row = await get(client, 'ExceptionCase', assessment.sourceExceptionId);
  ownCase(row, staffId, linkedCustomerId);
  if (row.status !== 'RESOLVED') fail('CASE_NOT_RESOLVED', 'Resolve the case with documented evidence before recording an outcome.');
  if (!['CONFIRMED_FRAUD', 'LEGITIMATE', 'INCONCLUSIVE'].includes(p.outcome)) fail('INVALID_OUTCOME');
  const notes = String(p.notes ?? '').trim();
  const refs = Array.isArray(p.evidenceRefs) ? [...new Set(p.evidenceRefs)] : [];
  if (notes.length < 20 || notes.length > 2000 || !refs.length || refs.length > 10 || refs.some(r => typeof r !== 'string' || !r.trim() || r.length > 200)) fail('EVIDENCE_REQUIRED', 'Add evidence references and at least 20 characters explaining the outcome.');
  if (!Number.isFinite(Date.parse(assessment.createdAt)) || Date.parse(assessment.createdAt) >= Date.now()) fail('INVALID_SNAPSHOT');
  return write(client, 'RiskLabel', { assessmentId: assessment.id, sourceExceptionId: row.id, reviewedById: staffId, resolutionHash: riskResolutionHash(row), outcome: p.outcome, evidenceRefs: refs, notes, createdAt: new Date().toISOString() });
}
export async function reviewRiskLabel(client: any, staffId: string, p: any, linkedCustomerId?: string | null) {
  const label = await get(client, 'RiskLabel', p.labelId);
  if (label.reviewedById === staffId) fail('INDEPENDENT_REVIEW_REQUIRED', 'A different risk reviewer must confirm this label.');
  const current = await client.models.RiskLabel.riskLabelsByAssessment({ assessmentId: label.assessmentId }, { limit: 20, sortDirection: 'DESC' });
  if (current.errors?.length) fail('RISK_UNAVAILABLE');
  if (latest(current.data)?.id !== label.id) fail('LABEL_SUPERSEDED', 'Review the latest outcome label instead.');
  const row = await get(client, 'ExceptionCase', label.sourceExceptionId);
  ownCase(row, staffId, linkedCustomerId);
  if (row.status !== 'RESOLVED') fail('CASE_NOT_RESOLVED');
  if (label.resolutionHash !== riskResolutionHash(row)) fail('OUTCOME_STALE', 'The case changed. Record a new outcome before independent review.');
  if (!['APPROVED', 'REJECTED'].includes(p.decision)) fail('INVALID_DECISION');
  const reason = String(p.reason ?? '').trim();
  if (reason.length < 20 || reason.length > 1000) fail('REASON_REQUIRED', 'Explain the review in at least 20 characters.');
  return write(client, 'RiskLabelReview', { labelId: label.id, reviewedById: staffId, decision: p.decision, reason, createdAt: new Date().toISOString() });
}

/** Offline dataset preparation only. No training or automatic decisions are enabled. */
export function buildRiskDataset(assessments: any[], labels: any[], reviews: any[], cases: any[] = []) {
  const output = [];
  for (const a of assessments) {
    const candidates = labels.filter(l => l.assessmentId === a.id);
    const label = latest(candidates);
    if (label && candidates.some(l => l.id !== label.id && l.createdAt === label.createdAt && l.outcome !== label.outcome)) continue;
    if (!label || !['CONFIRMED_FRAUD', 'LEGITIMATE'].includes(label.outcome) || label.sourceExceptionId !== a.sourceExceptionId) continue;
    const currentCase = cases.find(c => c.id === label.sourceExceptionId);
    if (!currentCase || currentCase.status !== 'RESOLVED' || label.resolutionHash !== riskResolutionHash(currentCase) || a.groupKey !== hash(`risk-group:${currentCase.userId ?? currentCase.agreementId ?? currentCase.id}`)) continue;
    const decisions = new Map<string, any>();
    for (const r of reviews.filter(r => r.labelId === label.id && typeof r.reviewedById === 'string' && !!r.reviewedById && r.reviewedById !== label.reviewedById && Number.isFinite(Date.parse(r.createdAt)) && Date.parse(r.createdAt) > Date.parse(label.createdAt))) {
      const current = decisions.get(r.reviewedById); if (!current || latest([current, r]) === r) decisions.set(r.reviewedById, r);
    }
    if (![...decisions.values()].some(r => r.decision === 'APPROVED') || [...decisions.values()].some(r => r.decision === 'REJECTED')) continue;
    const observed = Date.parse(a.createdAt), labelled = Date.parse(label.createdAt);
    if (!Number.isFinite(observed) || !Number.isFinite(labelled) || observed >= labelled || a.mode !== 'SHADOW_RULES' || a.engineVersion !== RISK_ENGINE_VERSION) continue;
    let features: any;
    try { features = parse(a.features); } catch { continue; }
    if (!features || !['OPEN', 'IN_PROGRESS'].includes(features.status) || !/^[a-f0-9]{64}$/.test(a.groupKey ?? '') || !RISK_KINDS.has(features.kind) || !['LOW', 'MEDIUM', 'HIGH', 'UNKNOWN'].includes(features.severity) || (features.ageHours !== null && (!Number.isInteger(features.ageHours) || features.ageHours < 0))) continue;
    output.push({ exampleId: hash(`${a.id}:${label.id}`), groupKey: a.groupKey, observedAt: a.createdAt, labelledAt: label.createdAt,
      features: { kind: features.kind, severity: features.severity, ageHours: features.ageHours }, target: label.outcome === 'CONFIRMED_FRAUD' ? 1 : 0, engineVersion: a.engineVersion });
  }
  return output;
}
