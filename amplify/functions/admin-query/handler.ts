import { readOverview } from '../shared/overview-rollup';
import { customerIdentities } from '../shared/customer-identities';
import { loadCustomerRecords, customerDirectory, customerJourney } from '../shared/customer-journey';
import { riskResolutionHash } from '../shared/risk-learning';
import { requireWhatsAppReply } from '../shared/whatsapp-support';
import { avaStaffReview } from '../shared/ava-staff';
import { claimAvaRequest } from '../shared/ava-usage';
import { GetObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/admin-query';
import type { Schema } from '../../data/resource';
import { caller, fail } from '../shared/auth.utils';
import { can, roleOf, ROLE_PERMISSIONS } from '../shared/admin-permissions';
import { canViewAdmin } from '../shared/admin-view-permissions';
import { verifyChain } from '../shared/proof-chain';
import { redactAdmin } from '../shared/admin-redaction';
import { listAll } from '../shared/list-all';
import { disputeCopilot } from '../shared/dispute-copilot';
import { staffSecurity, sourceIp, offShift, JIT_PERMISSIONS } from '../shared/staff-security';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const maskPhone = (p?: string | null) => p ? `${p.slice(0, 7)}•••${p.slice(-2)}` : null;
const maskUser = (u: any, reveal: boolean) => u && ({ id: u.id, name: `${u.legalFirstName ?? u.firstName} ${(u.legalLastName ?? u.lastName ?? '').slice(0, reveal ? 99 : 1)}${reveal ? '' : '.'}`, phone: reveal ? u.phoneNumber : maskPhone(u.phoneNumber), tier: u.kycTier ?? 'PHONE', trust: u.trustScore, status: u.accountStatus ?? 'ACTIVE', lifetimeVolume: u.lifetimeVolume ?? 0 });

/**
 * adminQuery(view, params) — read models for the console. PII masked unless the caller has pii.reveal
 * AND passes params.reveal=true (each reveal is audited).
 */
export const handler: Schema['adminQuery']['functionHandler'] = async (event) => {
  const { sub, groups } = caller(event);
  const role = roleOf(groups);
  const { data: me } = await client.models.StaffMember.get({ id: sub });
  if (!role || !me || me.status !== 'ACTIVE') fail('FORBIDDEN');
  const security = await staffSecurity(client, event, me, role);
  const { overrides } = security;
  if (!canViewAdmin(role, event.arguments.view, overrides)) fail('FORBIDDEN');
  const p = typeof event.arguments.params === 'string' ? JSON.parse(event.arguments.params) : (event.arguments.params ?? {});
  const reveal = !!p.reveal && can(role, 'pii.reveal', overrides);
  if (p.reveal && !reveal) fail('FORBIDDEN');
  if (reveal) {
    const reason = String(p.reason ?? '').trim();
    if (reason.length < 5 || reason.length > 1000) fail('REASON_REQUIRED', 'Explain why you need to reveal customer data.');
    const outsideShift = offShift(me.shift);
    const audit = await client.models.AdminAuditLog.create({ actorId: sub, actorName: me.name, action: 'pii.reveal', targetType: event.arguments.view, targetId: p.id ?? null, reason, sensitive: true, ip: sourceIp(event), offShift: outsideShift, createdAt: new Date().toISOString() });
    if (audit.errors?.length || !audit.data) fail('AUDIT_FAILED', 'The data reveal could not be recorded. Try again.');
    if (outsideShift && security.policy.alertOffShift) await client.models.ExceptionCase.create({ kind: 'INSIDER_RISK', severity: 'HIGH', status: 'OPEN', userId: sub, summary: 'Customer data revealed outside the employee’s shift.', suggestedAction: 'Review the associated staff audit entry.', createdAt: new Date().toISOString() });
  }
  const since = (days: number) => new Date(Date.now() - days * 86_400_000).toISOString();

  const views: Record<string, () => Promise<any>> = {
    async me() {
      const perms = [...new Set([...ROLE_PERMISSIONS.SUPER_ADMIN, 'access.request'])].filter(k => can(role, k as any, overrides));
      return { id: me.id, name: me.name, email: me.email, role, permissions: perms, validUntil: security.activeGrants.map(g => g.expiresAt).sort()[0] ?? null };
    },
    async customers() { return customerDirectory(await loadCustomerRecords(client, customerIdentities), p, reveal); },
    async customerJourney() {
      const records = await loadCustomerRecords(client, customerIdentities);
      const record = records.get(String(p.id ?? ''));
      if (!record) fail('NOT_FOUND');
      return customerJourney(client, record, reveal);
    },
    async myAccess() {
      const requests = await listAll<any>(nextToken => client.models.ApprovalRequest.approvalsByRequester({ requestedById: sub }, { nextToken }));
      return { grants: security.activeGrants, requests: requests.filter(a => a.action === 'access.grant').slice(-50), requestable: JIT_PERMISSIONS.filter(perm => security.permanent[perm] !== false && !can(role, perm, security.permanent)),
        policy: security.policy, currentIp: sourceIp(event) ?? null };
    },
    /** v7 · agreed cancellations above ₦50,000 awaiting review + recent cancellations with fee handling. */
    /** Time-limited link to a stored file. Goes through here so every view is permission-checked and audited. */
    async fileUrl() {
      const key = String(p.key ?? '');
      if (!/^(kyc|kyb|disputes|deliveries|agreements)\//.test(key) || key.includes('..')) fail('INVALID_KEY');
      if (/^(kyc|kyb)\//.test(key) && (!reveal || !canViewAdmin(role, 'kycQueue', overrides))) fail('FORBIDDEN', 'You don’t have access to identity documents.');
      if (key.startsWith('disputes/') && !canViewAdmin(role, 'dispute', overrides)) fail('FORBIDDEN');
      if (key.startsWith('deliveries/') && !canViewAdmin(role, 'shipment', overrides)) fail('FORBIDDEN');
      await client.models.AdminAuditLog.create({ actorId: sub, actorName: me.name, action: 'file.view', targetType: 'File', targetId: key, sensitive: true, createdAt: new Date().toISOString() });
      return { url: await getSignedUrl(new S3Client({}), new GetObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key }), { expiresIn: 300 }) };
    },
    async cancellations() {
      const { data: review } = await client.models.Agreement.agreementsByCancelRequestStatus({ cancelRequestStatus: 'REVIEW' }, { limit: 200 });
      const users = new Map<string, any>();
      const user = async (id?: string | null) => { if (!id) return null; if (!users.has(id)) users.set(id, (await client.models.User.get({ id })).data); return maskUser(users.get(id), reveal); };
      const rows = [];
      for (const a of review) {
        const { data: tx } = await client.models.Transaction.list({ filter: { agreementId: { eq: a.id }, status: { eq: 'SUCCESSFUL' } } });
        const { data: msgs } = await client.models.AgreementMessage.list({ filter: { agreementId: { eq: a.id } }, limit: 20 }).catch(() => ({ data: [] as any[] }));
        rows.push({ id: a.id, code: a.shortCode, amount: a.amount, description: a.description, status: a.status, reason: a.cancelRequestReason,
          requestedAt: a.cancelRequestedAt, requestedBy: a.cancelRequestedById === a.senderId ? 'BUYER' : 'SELLER',
          buyer: await user(a.senderId), seller: await user(a.recipientId), paid: tx[0]?.amount ?? 0, paidWith: tx[0]?.paymentMethodType ?? null,
          // laundering signals: very fast round-trip, first deal between the two, high amount
          minutesFundedToRequest: a.fundedAt && a.cancelRequestedAt ? Math.round((Date.parse(a.cancelRequestedAt) - Date.parse(a.fundedAt)) / 60000) : null,
          chatCount: msgs.length });
      }
      const recent: any[] = [];
      for (const s of ['CANCELLED', 'REJECTED'] as const) {
        const { data } = await client.models.Agreement.agreementsByStatus({ status: s, createdAt: { ge: since(p.days ?? 30) } }, { limit: 300 });
        recent.push(...data.filter(a => a.cancelReason).map(a => ({ id: a.id, code: a.shortCode, amount: a.amount, reason: a.cancelReason, cancelledAt: a.cancelledAt })));
      }
      const { data: openRec } = await client.models.FeeRecovery.list({ filter: { status: { eq: 'OPEN' } }, limit: 500 });
      return { review: rows, recent: recent.sort((x, y) => String(y.cancelledAt).localeCompare(String(x.cancelledAt))).slice(0, 100),
        feeRecoveries: { open: openRec.length, openAmount: openRec.reduce((s, r) => s + r.amount, 0), items: openRec.slice(0, 50).map(r => ({ id: r.id, sellerId: r.sellerId, agreementId: r.agreementId, amount: r.amount, reason: r.reason, createdAt: r.createdAt })) } };
    },
    async overview() {
      return readOverview(p.days ?? 0, (client as any).overviewStore, (client as any).overviewTables);
    },
    async transactions() {
      const data = await listAll<any>(nextToken => p.status
        ? client.models.Agreement.agreementsByStatus({ status: p.status }, { limit: 200, sortDirection: 'DESC', nextToken })
        : client.models.Agreement.list({ limit: 200, nextToken }));
      const search = String(p.q ?? '').trim().toLowerCase();
      const rows = data.filter(a => !search || String(a.shortCode ?? '').toLowerCase().includes(search) || String(a.description ?? '').toLowerCase().includes(search))
        .sort((a, b) => String(b.createdAt ?? '').localeCompare(String(a.createdAt ?? '')));
      return rows.map(a => ({ id: a.id, code: a.shortCode, amount: a.amount, status: a.status, category: a.category, description: a.description, deliveryMethod: a.deliveryMethod, autoReleaseBlocked: a.autoReleaseBlocked, createdAt: a.createdAt, senderId: a.senderId, recipientId: a.recipientId }));
    },
    async transaction() {
      const { data: a } = await client.models.Agreement.get({ id: p.id });
      if (!a) fail('NOT_FOUND');
      const [s, r] = await Promise.all([a.senderId ? client.models.User.get({ id: a.senderId }) : null, a.recipientId ? client.models.User.get({ id: a.recipientId }) : null]);
      const { data: hist } = await client.models.StatusHistory.list({ filter: { entityId: { eq: a.id } }, limit: 100 });
      const { data: msgs } = await client.models.AgreementMessage.messagesByAgreement({ agreementId: a.id }, { limit: 200 });
      return { agreement: a, buyer: maskUser(s?.data, reveal), seller: maskUser(r?.data, reveal), history: hist, chat: msgs };
    },
    async disputes() {
      const { data } = await client.models.Dispute.list({ filter: p.status ? { status: { eq: p.status } } : undefined, limit: 200 });
      return data.map(d => ({ id: d.id, agreementId: d.agreementId, reason: d.reason, status: d.status, stage: d.stage, priority: d.priority, isLateClaim: d.isLateClaim, respondBy: d.respondBy, assigneeName: d.assigneeName, createdAt: d.createdAt }));
    },
    async dispute() {
      const { data: d } = await client.models.Dispute.get({ id: p.id });
      if (!d) fail('NOT_FOUND');
      const { data: ev } = await client.models.DisputeEvidence.evidenceByDispute({ disputeId: d.id });
      const { data: msgs } = await client.models.DisputeMessage.messagesByDispute({ disputeId: d.id });
      const { data: a } = await client.models.Agreement.get({ id: d.agreementId });
      const { data: events } = a?.activeShipmentId ? await client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: a.activeShipmentId }) : { data: [] as any[] };
      return { dispute: d, agreement: a, evidence: ev, messages: msgs, deliveryEvents: events, chain: verifyChain(events) };
    },
    async avaOperations() { return avaStaffReview(client, sub, 'OPERATIONS', p.question); },
    async riskAssessments() {
      const r = await client.models.RiskAssessment.riskAssessmentsByQueue({ queueKey: 'SHADOW_RULES' }, { limit: 50, sortDirection: 'DESC' });
      if (r.errors?.length) fail('RISK_UNAVAILABLE');
      return { assessments: r.data, partial: !!r.nextToken, modelStatus: 'NO_TRAINED_MODEL' };
    },
    async riskAssessment() {
      const a = await client.models.RiskAssessment.get({ id: p.id });
      if (a.errors?.length) fail('RISK_UNAVAILABLE');
      if (!a.data) fail('NOT_FOUND');
      const labels = await client.models.RiskLabel.riskLabelsByAssessment({ assessmentId: p.id }, { limit: 20, sortDirection: 'DESC' });
      if (labels.errors?.length) fail('RISK_UNAVAILABLE');
      const latest = [...labels.data].sort((a: any, b: any) => String(b.createdAt).localeCompare(String(a.createdAt)) || String(b.id).localeCompare(String(a.id)))[0];
      const reviews = latest ? await client.models.RiskLabelReview.riskReviewsByLabel({ labelId: latest.id }, { limit: 50, sortDirection: 'DESC' }) : { data: [], nextToken: null };
      if ('errors' in reviews && reviews.errors?.length) fail('RISK_UNAVAILABLE');
      const source = await client.models.ExceptionCase.get({ id: a.data.sourceExceptionId });
      if (source.errors?.length) fail('RISK_UNAVAILABLE');
      return { assessment: a.data, caseStatus: source.data?.status ?? 'UNKNOWN', sourceCase: source.data ? { id: source.data.id, kind: source.data.kind, status: source.data.status, summary: source.data.summary, resolution: source.data.resolution, agreementId: source.data.agreementId } : null, labelCurrent: !!source.data && latest?.resolutionHash === riskResolutionHash(source.data), labels: labels.data, reviews: reviews.data, partial: !!labels.nextToken || !!reviews.nextToken, modelStatus: 'NO_TRAINED_MODEL' };
    },
    async avaRisk() { return avaStaffReview(client, sub, 'RISK', p.question); },
    async disputeCopilot() {
      await claimAvaRequest(client, `staff:${sub}`);
      const audit = await client.models.AdminAuditLog.create({ actorId: sub, actorName: me.name, action: 'copilot.dispute', targetType: 'Dispute', targetId: p.id, createdAt: new Date().toISOString() });
      if (audit.errors?.length || !audit.data) fail('AUDIT_FAILED');
      return disputeCopilot(client, p.id, p.question);
    },
    async kycQueue() {
      const { data: ids } = await client.models.IdentityVerification.identityVerificationsByStatus({ status: 'MANUAL_REVIEW' });
      const { data: biz } = await client.models.BusinessVerification.list({ filter: { or: [{ status: { eq: 'SUBMITTED' } }, { status: { eq: 'UNDER_REVIEW' } }] } });
      return { identity: ids.map(v => ({ ...v, ninHash: undefined })), business: biz };
    },
    async deliveries() {
      const out: any = {};
      for (const st of ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'ISSUE'] as const) {
        const { data } = await client.models.Shipment.shipmentsByStatus({ status: st }, { limit: 200 });
        out[st] = data.map(s => ({ id: s.id, agreementId: s.agreementId, method: s.method, status: s.status, provider: s.provider, busCompany: s.busCompany, destinationPark: s.destinationPark, waybillNumber: s.waybillNumber, riderName: s.riderName, riderPhone: reveal ? s.riderPhone : maskPhone(s.riderPhone), lastLocationAt: s.lastLocationAt, hasPackingVideo: !!s.packingVideoKey, createdAt: s.createdAt }));
      }
      return out;
    },
    async shipment() {
      const { data: s } = await client.models.Shipment.get({ id: p.id });
      if (!s) fail('NOT_FOUND');
      const { data: events } = await client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: s.id });
      return { shipment: { ...s, handoverCodeHash: undefined, riderPhone: reveal ? s.riderPhone : maskPhone(s.riderPhone) }, events, chain: verifyChain(events) };
    },
    async support() {
      const rows = await listAll(nextToken => client.models.SupportThread.supportThreadsByStatus({ status: p.status ?? 'WAITING_HUMAN' }, { limit: 200, nextToken }));
      return rows.filter(t => p.channel === 'WHATSAPP' ? t.channel === 'WHATSAPP' : t.channel !== 'WHATSAPP')
        .sort((a, b) => (b.updatedAt ?? b.createdAt ?? '').localeCompare(a.updatedAt ?? a.createdAt ?? ''));
    },
    async supportThread() {
      const { data: t } = await client.models.SupportThread.get({ id: p.id });
      const msgs = await listAll(nextToken => client.models.SupportMessage.supportMessagesByThread({ threadId: p.id }, { limit: 200, nextToken }));
      let replyBlocked: string | null = null;
      if (t?.channel === 'WHATSAPP') {
        try { requireWhatsAppReply(t); } catch (e: any) { replyBlocked = e.message; }
      }
      return { thread: t, messages: msgs.sort((a, b) => (a.createdAt ?? '').localeCompare(b.createdAt ?? '')), replyBlocked };
    },
    async exceptions() {
      const { data } = await client.models.ExceptionCase.exceptionsByStatus({ status: p.status ?? 'OPEN' }, { limit: 300 });
      return data;
    },
    /** Scam shield reports, newest first. Staff see the reporter so false or abusive reports can be removed. */
    async scamReports() {
      const { data } = await client.models.ScamReport.list({ limit: 500 });
      const rows = (data ?? []).sort((a: any, b: any) => String(b.createdAt).localeCompare(String(a.createdAt))).slice(0, 150);
      return rows.map((r: any) => ({ id: r.id, subject: reveal ? r.subjectKey : String(r.subjectKey).replace(/\d(?=\d{4})/g, '•'), type: r.subjectType, note: r.note ?? null,
        reporterId: r.reporterId, reportedUserId: r.reportedUserId ?? null, removed: !!r.removedAt, createdAt: r.createdAt }));
    },
    /** Recent public questions on listings, newest first, for moderation. Askers are shown by first name only. */
    async listingQuestions() {
      const { data } = await client.models.ListingQuestion.list({ limit: 300 });
      const rows = (data ?? []).sort((a: any, b: any) => String(b.createdAt).localeCompare(String(a.createdAt))).slice(0, 100);
      const titles = new Map<string, string>();
      for (const id of new Set(rows.map((q: any) => q.listingId))) titles.set(id, (await client.models.Listing.get({ id })).data?.title ?? '');
      return rows.map((q: any) => ({ id: q.id, listingTitle: titles.get(q.listingId) ?? '', sellerId: q.sellerId, question: q.question, answer: q.answer ?? null, hidden: !!q.hidden, createdAt: q.createdAt }));
    },
    async user() {
      const { data: u } = await client.models.User.get({ id: p.id });
      if (!u) fail('NOT_FOUND');
      const { data: ids } = await client.models.IdentityVerification.identityVerificationsByUser({ userId: u.id });
      // Only what the page shows. Legal names, hashes and selfie keys stay out unless the reviewer may reveal them.
      const verifications = ids.map(v => ({ id: v.id, idType: v.idType, ninLast4: v.ninLast4, status: v.status, failureReason: v.failureReason,
        livenessPassed: v.livenessPassed, createdAt: v.createdAt,
        ...(reveal ? { legalFirstName: v.legalFirstName, legalLastName: v.legalLastName, nameMatchScore: v.nameMatchScore, faceMatchScore: v.faceMatchScore } : {}) }));
      const { data: [store] } = await client.models.Storefront.storefrontByOwner({ ownerId: u.id });
      return { user: maskUser(u, reveal), verifications,
        storefront: store ? { id: store.id, handle: store.handle, name: store.name, status: store.status, createdAt: store.createdAt } : null };
    },
    async team() {
      if (!can(role, 'team.manage', overrides) && !can(role, 'audit.read', overrides)) fail('FORBIDDEN');
      const { data: staff } = await client.models.StaffMember.list({ limit: 500 });
      const { data: approvals } = await client.models.ApprovalRequest.approvalsByStatus({ status: 'PENDING' });
      return { staff, approvals };
    },
    async myApprovals() {
      const { data } = await client.models.ApprovalRequest.approvalsByRequester({ requestedById: sub }, { sortDirection: 'DESC', limit: 50 });
      return data.filter(a => a.status === 'APPROVED' || a.status === 'PENDING' || a.status === 'REJECTED');
    },
    async audit() {
      if (!can(role, 'audit.read', overrides)) fail('FORBIDDEN');
      const { data } = p.actorId ? await client.models.AdminAuditLog.auditByActor({ actorId: p.actorId }, { sortDirection: 'DESC', limit: 300 })
        : await client.models.AdminAuditLog.list({ limit: 300 });
      return data;
    },
    /** Insider-risk: per staff member, sensitive actions + PII reveals + off-shift activity in the last 7 days. */
    async insiderRisk() {
      if (!can(role, 'audit.read', overrides)) fail('FORBIDDEN');
      const { data: staff } = await client.models.StaffMember.list({ limit: 500 });
      const out = [];
      for (const s of staff) {
        const { data: logs } = await client.models.AdminAuditLog.auditByActor({ actorId: s.id, createdAt: { ge: since(7) } }, { limit: 1000 });
        const actual = logs.filter(l => !l.action.startsWith('attempt:'));
        const sensitive = actual.filter(l => l.sensitive).length;
        const reveals = logs.filter(l => l.action === 'pii.reveal').length;
        const offShiftCount = actual.filter(l => l.offShift === true || offShift(s.shift, new Date(l.createdAt!))).length;
        const score = Math.min(100, sensitive * 3 + reveals * 4 + offShiftCount * 6);
        out.push({ staffId: s.id, name: s.name, role: s.role, sensitive, reveals, offShift: offShiftCount, score });
      }
      return out.sort((a, b) => b.score - a.score);
    },
  };
  const v = views[event.arguments.view];
  if (!v) fail('UNKNOWN_VIEW');
  const result = await v();
  // Staff's own session metadata is not customer PII; every customer-data view is sanitized at the boundary.
  return JSON.stringify(['me', 'fileUrl'].includes(event.arguments.view) ? result : redactAdmin(result, reveal));
};
