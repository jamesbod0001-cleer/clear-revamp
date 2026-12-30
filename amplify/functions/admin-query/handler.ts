import { RULES } from '../shared/rules';
import { noticeIsLive } from '../shared/service-notice';
import { kindOf, courierName } from '../shared/delivery-rules';
import { readOverview, repliesOverdue, periodStart } from '../shared/overview-rollup';
import { customerIdentities } from '../shared/customer-identities';
import { loadCustomerSupport } from '../shared/customer-support';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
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
import { writeStaffAudit } from '../shared/admin-audit';
import { can, roleOf, ROLE_PERMISSIONS, DUAL_APPROVAL, inviteRoles, staffGrants } from '../shared/admin-permissions';
import { waQueue, isWhatsAppCase, decisionsFor, timeline, ownerOf, HIGH_TARGET_MS } from '../shared/wa-exceptions';
import { opsSwitchRows } from '../shared/ops-switches';
import { boostRows, dropRows, promoRows } from '../shared/store-oversight';
import { canViewAdmin, previewScope } from '../shared/admin-view-permissions';
import { readFeed, readWhatsAppDeals } from '../shared/overview-feed';
import { capped, feesBreakdown, signupFunnel, accountsWithoutNin, deliveryMethods, disputeSplit, topCities, topSellers, operationsHealth, messageCounts } from '../shared/overview-insights';
import { DynamoDBDocumentClient, GetCommand as DocGet, PutCommand as DocPut } from '@aws-sdk/lib-dynamodb';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { verifyChain } from '../shared/proof-chain';
import { redactAdmin } from '../shared/admin-redaction';
import { listAll } from '../shared/list-all';
import { supportQueue } from '../shared/support-priority';
import { payoutWaiting, sellerPayoutAccounts } from '../shared/payout-hold';
import { newBankWaitFor, onlyBank } from '../shared/new-bank-hold';
import { disputeCopilot } from '../shared/dispute-copilot';
import { itemIdentityForStaff } from '../shared/item-identity';
import { staffSecurity, sourceIp, offShift, JIT_PERMISSIONS } from '../shared/staff-security';
import { requireStaffTotp } from '../shared/staff-totp';
import { payCodeQueue } from '../shared/pay-code-review';
import { BULK_LIMIT, deviceClusters, legacyAccounts } from '../shared/identity-integrity';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const cognito = new CognitoIdentityProviderClient({});

const maskPhone = (p?: string | null) => p ? `${p.slice(0, 7)}•••${p.slice(-2)}` : null;
const maskUser = (u: any, reveal: boolean) => u && ({ id: u.id, name: `${u.legalFirstName ?? u.firstName} ${(u.legalLastName ?? u.lastName ?? '').slice(0, reveal ? 99 : 1)}${reveal ? '' : '.'}`, phone: reveal ? u.phoneNumber : maskPhone(u.phoneNumber), tier: u.kycTier ?? 'PHONE', trust: u.trustScore, status: u.accountStatus ?? 'ACTIVE', lifetimeVolume: u.lifetimeVolume ?? 0 });

const cacheDb = DynamoDBDocumentClient.from(new DynamoDBClient({}), { marshallOptions: { removeUndefinedValues: true } });
/** Every Admin-Overview panel for one period, from the tables (at most INSIGHT_CAP rows a source; `capped` lists any cut short). */
async function buildInsights(days: number, now: number) {
  const from = days ? new Date(periodStart(days, new Date(now))).toISOString() : null;
  const list = (model: string, filter?: any) => capped(nextToken => (client.models as any)[model].list({ ...(filter ? { filter } : {}), limit: 1000, nextToken }));
  const recent = from ? { createdAt: { ge: from } } : undefined;
  const identities = (client as any).identities ?? customerIdentities;
  const [users, staff, ids, shipments, codeEvents, disputes, agreements, payouts, cards, support, notices, asks, directory] = await Promise.all([
    list('User'), list('StaffMember'), list('IdentityVerification', recent), list('Shipment', recent), list('DeliveryEvent', { type: { eq: 'CODE_CONFIRMED' } }),
    list('Dispute', recent), list('Agreement', recent), list('Payout', recent), list('Transaction', { and: [{ paymentMethodType: { eq: 'CARD' } }, ...(recent ? [recent] : [])] }),
    list('SupportMessage', recent), list('NotificationDelivery', { and: [{ status: { eq: 'SENT' } }, ...(recent ? [recent] : [])] }),
    list('AdminAuditLog', { action: { eq: 'identity.askReverify' } }), identities().catch(() => null),
  ]);
  const staffIds = new Set<string>([...staff.rows.map(r => r.id), ...(directory?.staffIds ?? [])]);
  const messages = messageCounts(notices.rows, from);
  const cappedSources = Object.entries({ users, ids, shipments, codeEvents, disputes, agreements, payouts, cards, support, notices, asks }).filter(([, v]) => v.capped).map(([k]) => k);
  return {
    days, from, computedAt: new Date(now).toISOString(), capped: cappedSources,
    signup: directory ? signupFunnel(directory.users, staffIds, ids.rows, users.rows, from) : null,
    accountsWithoutNin: accountsWithoutNin(users.rows, staffIds, asks.rows),
    deliveries: deliveryMethods(shipments.rows, new Set(codeEvents.rows.map(e => e.shipmentId)), from),
    disputes: disputeSplit(disputes.rows, from),
    cities: topCities(shipments.rows, from),
    topSellers: topSellers(agreements.rows, from).map(r => ({ ...r, seller: maskUser(users.rows.find(u => u.id === r.sellerId), false) })),
    operations: operationsHealth({ payouts: payouts.rows, transactions: cards.rows, messages: support.rows, users: users.rows, staffIds, from, now }),
    messages,
  };
}

/**
 * adminQuery(view, params) — read models for the console. PII masked unless the caller has pii.reveal
 * AND passes params.reveal=true (each reveal is audited).
 */
export const handler: Schema['adminQuery']['functionHandler'] = async (event) => {
  const { sub, groups } = caller(event);
  const realRole = roleOf(groups);
  const { data: me } = await client.models.StaffMember.get({ id: sub });
  if (!realRole || !me || me.status !== 'ACTIVE') fail('FORBIDDEN');
  await requireStaffTotp(cognito, process.env.USER_POOL_ID, sub);
  const security = await staffSecurity(client, event, me, realRole);
  const p = typeof event.arguments.params === 'string' ? JSON.parse(event.arguments.params) : (event.arguments.params ?? {});
  // "View as role": a Super admin sees another role's pages, never more than they may see themselves, and reveals nothing.
  const scope = previewScope(realRole, security.overrides, p.previewRole);
  const { role, overrides } = scope;
  if (scope.preview && p.reveal) fail('FORBIDDEN', 'Customer data can’t be revealed while previewing another role.');
  if (!canViewAdmin(role, event.arguments.view, overrides)) fail('FORBIDDEN');
  const reveal = !!p.reveal && can(role, 'pii.reveal', overrides);
  if (p.reveal && !reveal) fail('FORBIDDEN');
  if (reveal) {
    const reason = String(p.reason ?? '').trim();
    if (reason.length < 5 || reason.length > 1000) fail('REASON_REQUIRED', 'Explain why you need to reveal customer data.');
    const outsideShift = offShift(me.shift, new Date(), me.timeZone);
    await writeStaffAudit(client, { actorId: sub, actorName: me.name, action: 'pii.reveal', targetType: event.arguments.view, targetId: p.id ?? null, reason, sensitive: true, ip: sourceIp(event), offShift: outsideShift, createdAt: new Date().toISOString() },
      { required: true, message: 'The data reveal could not be recorded. Try again.' });
    if (outsideShift && security.policy.alertOffShift) await client.models.ExceptionCase.create({ kind: 'INSIDER_RISK', severity: 'HIGH', status: 'OPEN', userId: sub, summary: 'Customer data revealed outside the employee’s shift.', suggestedAction: 'Review the associated staff audit entry.', createdAt: new Date().toISOString() });
  }
  const since = (days: number) => new Date(Date.now() - days * 86_400_000).toISOString();

  const views: Record<string, () => Promise<any>> = {
    async me() {
      const perms = [...new Set([...ROLE_PERMISSIONS.SUPER_ADMIN, 'access.request'])].filter(k => can(role, k as any, overrides));
      // Super admin only: what each other role would see, for "View as role" (already narrowed to this person's access).
      const previewRoles = realRole === 'SUPER_ADMIN' && !scope.preview ? Object.fromEntries((Object.keys(ROLE_PERMISSIONS) as (keyof typeof ROLE_PERMISSIONS)[])
        .filter(r => r !== 'SUPER_ADMIN').map(r => { const as = previewScope(realRole, security.overrides, r); return [r, perms.filter(k => can(as.role, k as any, as.overrides))]; })) : null;
      return { id: me.id, name: me.name, email: me.email, role, permissions: perms, validUntil: security.activeGrants.map(g => g.expiresAt).sort()[0] ?? null, previewRoles };
    },
    async customers() { return customerDirectory(await loadCustomerRecords(client, customerIdentities), p, reveal); },
    async customerJourney() {
      const records = await loadCustomerRecords(client, customerIdentities);
      const record = records.get(String(p.id ?? ''));
      if (!record) fail('NOT_FOUND');
      return customerJourney(client, record, reveal);
    },
    /** Why a customer is stuck: sign-in, ID verification and deliveries, each with the fix that applies. */
    async customerSupport() {
      if ((await client.models.StaffMember.get({ id: String(p.id ?? '') })).data) fail('NOT_FOUND');
      return loadCustomerSupport(client, cognito, process.env.USER_POOL_ID!, String(p.id ?? ''));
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
      if (!/^(kyc|kyb|disputes|deliveries|agreements|storefronts)\//.test(key) || key.includes('..')) fail('INVALID_KEY');
      if (/^(kyc|kyb)\//.test(key) && (!reveal || !canViewAdmin(role, 'kycQueue', overrides))) fail('FORBIDDEN', 'You don’t have access to identity documents.');
      if (key.startsWith('disputes/') && !canViewAdmin(role, 'dispute', overrides)) fail('FORBIDDEN');
      if (key.startsWith('deliveries/') && !canViewAdmin(role, 'shipment', overrides)) fail('FORBIDDEN');
      // No link to an ID document, dispute photo or delivery proof leaves here unless the view is on record.
      await writeStaffAudit(client, { actorId: sub, actorName: me.name, action: 'file.view', targetType: 'File', targetId: key, sensitive: true, ip: sourceIp(event), createdAt: new Date().toISOString() },
        { required: true, message: 'Opening this file could not be recorded. Try again.' });
      return { url: await getSignedUrl(new S3Client({}), new GetObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: key }), { expiresIn: 300 }) };
    },
    async cancellations() {
      const { data: review } = await client.models.Agreement.agreementsByCancelRequestStatus({ cancelRequestStatus: 'REVIEW' }, { limit: 200 });
      const users = new Map<string, any>();
      const user = async (id?: string | null) => { if (!id) return null; if (!users.has(id)) users.set(id, (await client.models.User.get({ id })).data); return maskUser(users.get(id), reveal); };
      const rows = [];
      // Each deal in review's own successful payments, by index, not every successful payment on Cleer.
      const paidBy = new Map<string, any>();
      await Promise.all(review.map(async a => {
        const paid = await listAll<any>(nextToken => client.models.Transaction.transactionsByAgreement({ agreementId: a.id }, { filter: { status: { eq: 'SUCCESSFUL' } }, nextToken }))
          .catch(() => fail('LOAD_FAILED', 'The payments for these cancellations could not be read. Try again.'));
        if (paid[0]) paidBy.set(a.id, paid[0]);
      }));
      for (const a of review) {
        const paid = paidBy.get(a.id);
        const { data: msgs } = await client.models.AgreementMessage.messagesByAgreement({ agreementId: a.id }, { limit: 20 });
        rows.push({ id: a.id, code: a.shortCode, amount: a.amount, description: a.description, status: a.status, reason: a.cancelRequestReason,
          requestedAt: a.cancelRequestedAt, requestedBy: a.cancelRequestedById === a.senderId ? 'BUYER' : 'SELLER',
          buyer: await user(a.senderId), seller: await user(a.recipientId), paid: paid?.amount ?? 0, paidWith: paid?.paymentMethodType ?? null,
          // laundering signals: very fast round-trip, first deal between the two, high amount
          minutesFundedToRequest: a.fundedAt && a.cancelRequestedAt ? Math.round((Date.parse(a.cancelRequestedAt) - Date.parse(a.fundedAt)) / 60000) : null,
          chatCount: msgs.length });
      }
      const recent: any[] = [];
      for (const s of ['CANCELLED', 'REJECTED'] as const) {
        const { data } = await client.models.Agreement.agreementsByStatus({ status: s, createdAt: { ge: since(p.days ?? 30) } }, { limit: 300 });
        recent.push(...data.filter(a => a.cancelReason).map(a => ({ id: a.id, code: a.shortCode, amount: a.amount, reason: a.cancelReason, cancelledAt: a.cancelledAt })));
      }
      const openRec = await listAll<any>(nextToken => client.models.FeeRecovery.list({ filter: { status: { eq: 'OPEN' } }, limit: 500, nextToken }));
      // Delivery Cleer paid on parcels refused for the seller's fault (shared/door-outcome.ts), in the chosen period.
      const from = since(p.days ?? 30);
      const covered = (await listAll<any>(nextToken => client.models.FeeRecovery.list({ filter: { reason: { beginsWith: 'DOOR_SELLER_FAULT:' } }, limit: 500, nextToken })))
        .filter(r => String(r.createdAt ?? '') >= from).sort((x, y) => String(y.createdAt).localeCompare(String(x.createdAt)));
      const perSeller = new Map<string, number>();
      for (const r of covered) perSeller.set(r.sellerId, (perSeller.get(r.sellerId) ?? 0) + 1);
      return { review: rows, recent: recent.sort((x, y) => String(y.cancelledAt).localeCompare(String(x.cancelledAt))).slice(0, 100),
        feeRecoveries: { open: openRec.length, openAmount: openRec.reduce((s, r) => s + r.amount, 0), items: openRec.slice(0, 50).map(r => ({ id: r.id, sellerId: r.sellerId, agreementId: r.agreementId, amount: r.amount, reason: r.reason, createdAt: r.createdAt })) },
        cleerCovered: { count: covered.length, amount: Math.round(covered.reduce((s, r) => s + Number(r.amount ?? 0), 0) * 100) / 100,
          items: covered.slice(0, 50).map(r => ({ agreementId: r.agreementId, sellerId: r.sellerId, amount: r.amount, reason: String(r.reason).slice('DOOR_SELLER_FAULT:'.length), sellerCount: perSeller.get(r.sellerId) ?? 1, createdAt: r.createdAt })) } };
    },
    async overview() {
      const base = await readOverview(p.days ?? 0, (client as any).overviewStore, (client as any).overviewTables);
      // Open disputes are few; count the late replies now (they go late with time, not with a change). A failed count
      // shows nothing rather than a wrong number.
      const disputesReplyOverdue = await Promise.all((['OPEN', 'UNDER_REVIEW'] as const).map(status =>
        listAll<any>(nextToken => client.models.Dispute.listDisputeByStatus({ status }, { limit: 500, nextToken }))))
        .then(lists => repliesOverdue(lists.flat()))
        .catch(() => null);
      // Admin-Overview "Awaiting review": ID reviews (rollup) + business checks + customers waiting for a person.
      const countBy = async (load: (nextToken?: string | null) => Promise<any>) => (await listAll<any>(load)).length;
      const [businessChecks, supportWaiting] = await Promise.all([
        Promise.all((['SUBMITTED', 'UNDER_REVIEW'] as const).map(status => countBy(nextToken => client.models.BusinessVerification.businessVerificationsByStatus({ status }, { limit: 500, nextToken }))))
          .then(n => n[0] + n[1]).catch(() => null),
        countBy(nextToken => client.models.SupportThread.supportThreadsByStatus({ status: 'WAITING_HUMAN' }, { limit: 500, nextToken })).catch(() => null),
      ]);
      const awaitingReview = businessChecks === null || supportWaiting === null ? null : (base.kycQueue ?? 0) + businessChecks + supportWaiting;
      return { ...base, disputesReplyOverdue, businessChecks, supportWaiting, awaitingReview };
    },
    /**
     * Admin-Overview panels read from the tables (overview-insights.ts), cached 5 minutes per period. Panels the reader's
     * role may not see are left out here, not just hidden in the console.
     */
    async overviewInsights() {
      const days = Number(p.days ?? 0);
      if (![0, 1, 7, 30, 90].includes(days)) fail('INVALID_PERIOD');
      const store = (client as any).overviewStore ?? cacheDb, table = (client as any).overviewTables?.projection ?? process.env.OVERVIEW_PROJECTION_TABLE;
      const key = `CACHE#insights#${days}`, now = Date.now();
      let all = table ? (await store.send(new DocGet({ TableName: table, Key: { id: key } }))).Item : null;
      if (!(all?.expiresAtMs > now)) {
        all = { id: key, response: await buildInsights(days, now), expiresAtMs: now + 5 * 60_000, expiresAt: Math.floor(now / 1000) + 86400 };
        if (table) await store.send(new DocPut({ TableName: table, Item: all }));
      }
      const r = all!.response;
      const may = (view: string) => canViewAdmin(role, view, overrides);
      // "Fees and what they cost": the period's fee totals (rollup) less provider charges, VAT and message costs.
      const totals = await readOverview(days, (client as any).overviewStore, (client as any).overviewTables).catch(() => null);
      const fees = totals ? feesBreakdown(totals.analytics, r.messages) : null;
      const people = may('customers') || may('kycQueue');
      return { ...r, fees, signup: people ? r.signup : null, accountsWithoutNin: people ? r.accountsWithoutNin : null, disputes: may('disputes') ? r.disputes : null,
        topSellers: may('customers') ? r.topSellers : null,
        operations: { ...r.operations, medianFirstReplyMinutes: may('support') ? r.operations.medianFirstReplyMinutes : null } };
    },
    /** Live activity: newest lines first, only those the reader's role may open. Stores started in the week are added. */
    async activityFeed() {
      const category = p.category ? String(p.category) : undefined;
      const feed = await readFeed(role, overrides, category, (client as any).overviewStore, (client as any).overviewTables?.aggregate);
      if (!category || category === 'STOREFRONTS') {
        const from = since(7);
        const stores = await listAll<any>(nextToken => client.models.Storefront.list({ filter: { createdAt: { ge: from } }, limit: 500, nextToken })).catch(() => [] as any[]);
        if (canViewAdmin(role, 'stores', overrides)) feed.items.push(...stores.map(st => ({ at: st.createdAt, cat: 'STOREFRONTS', view: 'stores', text: `New store started: ${st.handle}`, target: st.ownerId, amount: null })));
        feed.items.sort((a: any, b: any) => String(b.at).localeCompare(String(a.at)));
        feed.items = feed.items.slice(0, 80);
      }
      return feed;
    },
    /** One search box: a deal code, a customer (name or phone) or a store (name or handle). */
    async search() {
      const q = String(p.q ?? '').trim();
      if (q.length < 2 || q.length > 80) fail('INVALID', 'Type at least 2 characters.');
      const lower = q.toLowerCase(), digits = q.replace(/\D/g, '');
      const deals = (await listAll<any>(nextToken => client.models.Agreement.list({ limit: 1000, nextToken })))
        .filter(a => String(a.shortCode ?? '').toLowerCase().includes(lower)).slice(0, 10)
        .map(a => ({ id: a.id, code: a.shortCode, amount: a.amount, status: a.status, createdAt: a.createdAt }));
      let customers: any[] | null = null;
      if (can(role, 'customers.read', overrides)) {
        const users = await listAll<any>(nextToken => client.models.User.list({ limit: 1000, nextToken }));
        const staff = new Set((await listAll<any>(nextToken => client.models.StaffMember.list({ limit: 500, nextToken }))).map(x => x.id));
        customers = users.filter(u => !staff.has(u.id) && ([u.firstName, u.lastName, u.legalFirstName, u.legalLastName, u.businessName].filter(Boolean).join(' ').toLowerCase().includes(lower)
          || (digits.length >= 4 && String(u.phoneNumber ?? '').replace(/\D/g, '').includes(digits.replace(/^0/, ''))))).slice(0, 10).map(u => maskUser(u, false));
      }
      let stores: any[] | null = null;
      if (canViewAdmin(role, 'stores', overrides)) {
        stores = (await listAll<any>(nextToken => client.models.Storefront.list({ limit: 1000, nextToken })))
          .filter(st => `${st.name} ${st.handle}`.toLowerCase().includes(lower)).slice(0, 10)
          .map(st => ({ id: st.id, ownerId: st.ownerId, name: st.name, handle: st.handle, status: st.status }));
      }
      return { q, deals, customers, stores };
    },
    /** Deals made in WhatsApp chat or joined and paid there, newest first (marked since the WhatsApp sales page existed). */
    async whatsappSales() {
      const { marks, partial } = await readWhatsAppDeals((client as any).overviewStore, (client as any).overviewTables?.aggregate);
      const byDeal = new Map<string, { how: string[]; at: string }>();
      for (const m of marks) {
        const row = byDeal.get(m.dealId) ?? { how: [] as string[], at: String(m.at) };
        row.how.push(m.how); if (m.at < row.at) row.at = m.at;
        byDeal.set(m.dealId, row);
      }
      const ids = [...byDeal.keys()].sort((a, b) => byDeal.get(b)!.at.localeCompare(byDeal.get(a)!.at)).slice(0, 300);
      const deals = (await Promise.all(ids.map(id => client.models.Agreement.get({ id }).then(r => r.data).catch(() => null)))).filter(Boolean) as any[];
      const rows = deals.map(a => ({ id: a.id, code: a.shortCode, amount: a.amount, status: a.status, category: a.category, createdAt: a.createdAt,
        inChat: byDeal.get(a.id)!.how, storefrontOrder: !!a.storefrontListingId, markedAt: byDeal.get(a.id)!.at }));
      const paid = rows.filter(r => ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED', 'DISPUTED'].includes(r.status));
      return { rows, partial, totals: { deals: rows.length, paid: paid.length, paidValue: paid.reduce((n, r) => n + Number(r.amount ?? 0), 0),
        released: rows.filter(r => r.status === 'RELEASED').length } };
    },
    /** WhatsApp sales exceptions: open cases on deals made or paid in WhatsApp, or reported from the chat. */
    async whatsappExceptions() {
      const [{ marks, partial }, cases] = await Promise.all([
        readWhatsAppDeals((client as any).overviewStore, (client as any).overviewTables?.aggregate),
        Promise.all((['OPEN', 'IN_PROGRESS'] as const).map(status => listAll<any>(nextToken => client.models.ExceptionCase.exceptionsByStatus({ status }, { limit: 500, nextToken })))).then(r => r.flat()),
      ]);
      const rows = waQueue(cases, new Set(marks.map(m => m.dealId)));
      return { rows, partial, targetHighMinutes: HIGH_TARGET_MS / 60_000, late: rows.filter(r => r.late).length };
    },
    /** One WhatsApp case: what happened, the evidence with people masked, and the decisions the deal allows now. */
    async whatsappException() {
      const { data: c } = await client.models.ExceptionCase.get({ id: String(p.id ?? '') });
      if (!c) fail('NOT_FOUND');
      const { marks } = await readWhatsAppDeals((client as any).overviewStore, (client as any).overviewTables?.aggregate);
      if (!isWhatsAppCase(c as any, new Set(marks.map(m => m.dealId)))) fail('NOT_FOUND', 'This case is not about a WhatsApp sale.');
      const a = c.agreementId ? (await client.models.Agreement.get({ id: c.agreementId })).data : null;
      const dispute = a?.activeDisputeId ? (await client.models.Dispute.get({ id: a.activeDisputeId })).data : null;
      const [buyer, seller, history, chat, evidence, events] = await Promise.all([
        a?.senderId ? client.models.User.get({ id: a.senderId }).then(r => r.data) : null,
        a?.recipientId ? client.models.User.get({ id: a.recipientId }).then(r => r.data) : null,
        a ? listAll<any>(nextToken => client.models.StatusHistory.listByEntity({ entityId: a.id }, { nextToken })) : [],
        a ? client.models.AgreementMessage.messagesByAgreement({ agreementId: a.id }, { limit: 200 }).then(r => r.data ?? []) : [],
        dispute ? client.models.DisputeEvidence.evidenceByDispute({ disputeId: dispute.id }).then(r => r.data ?? []) : [],
        a?.activeShipmentId ? client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: a.activeShipmentId }).then(r => r.data ?? []) : [],
      ]);
      const money = can(role, 'refund.issue', overrides) || can(role, 'dispute.decide', overrides);
      const lastEvent = [...events].sort((x: any, y: any) => String(y.createdAt).localeCompare(String(x.createdAt)))[0];
      return {
        case: { id: c.id, kind: c.kind, severity: c.severity, status: c.status, summary: c.summary, suggestedAction: c.suggestedAction ?? null, owner: ownerOf(c.kind), taken: !!c.assigneeId, createdAt: c.createdAt },
        deal: a ? { id: a.id, code: a.shortCode, amount: a.amount, status: a.status, description: a.description, onHold: !!a.autoReleaseBlocked, holdReason: a.autoReleaseBlockReason ?? null } : null,
        // Always masked here: staff who need more open the deal page, where revealing is audited.
        buyer: maskUser(buyer, false), seller: maskUser(seller, false),
        timeline: timeline(history),
        evidence: { files: evidence.length, chatMessages: chat.length, deliveryUpdates: events.length, lastDelivery: lastEvent ? { type: lastEvent.type, at: lastEvent.createdAt } : null },
        dispute: dispute ? { id: dispute.id, reason: dispute.reason, status: dispute.status, stage: dispute.stage } : null,
        // A case summary is only offered where the existing dispute copilot can write one (there is a dispute).
        aiSummary: dispute ? 'DISPUTE_COPILOT' : null,
        decisions: money ? decisionsFor(a, dispute) : [],
      };
    },
    /** Emergency switches for WhatsApp selling. */
    async opsSwitches() { return { rows: await opsSwitchRows(client), canChange: realRole === 'SUPER_ADMIN' && !scope.preview }; },
    /** Sellers & stores oversight: live boosts, price drops and promo codes, with what needs a look first. */
    async storeOversight() {
      const [stores, listings, boosts, promos, questions] = await Promise.all([
        listAll<any>(nextToken => client.models.Storefront.list({ limit: 1000, nextToken })),
        listAll<any>(nextToken => client.models.Listing.list({ limit: 1000, nextToken })),
        listAll<any>(nextToken => client.models.ListingBoost.list({ filter: { endsAt: { gt: new Date().toISOString() } }, limit: 1000, nextToken })),
        listAll<any>(nextToken => client.models.StorePromo.list({ limit: 1000, nextToken })),
        can(role, 'support.reply', overrides) ? client.models.ListingQuestion.list({ limit: 300 }).then(r => r.data ?? []) : Promise.resolve(null),
      ]);
      const byStore = new Map(stores.map(st => [st.id, st]));
      const byListing = new Map(listings.map(l => [l.id, l]));
      const boostList = boostRows(boosts, byListing, byStore), drops = dropRows(listings, byStore), promoList = promoRows(promos, byStore);
      const flags = [
        ...drops.filter(d => d.flag).map(d => ({ kind: 'DROP', title: `${d.storeName} · ${d.title}`, detail: d.flag, listingId: d.listingId })),
        ...promoList.filter(x => x.flag).map(x => ({ kind: 'PROMO', title: `${x.storeName} · ${x.code}`, detail: x.flag, storefrontId: x.storefrontId })),
      ];
      return { boosts: boostList, drops, promos: promoList, flags,
        questions: questions ? { total: questions.length, hidden: questions.filter((q: any) => q.hidden).length, unanswered: questions.filter((q: any) => !q.answer && !q.hidden).length } : null };
    },
    /** Sellers' stores: status, seller, listings, views and sales. Suspend/restore use the existing store actions. */
    async stores() {
      const [stores, listings, deals] = await Promise.all([
        listAll<any>(nextToken => client.models.Storefront.list({ limit: 1000, nextToken })),
        listAll<any>(nextToken => client.models.Listing.list({ limit: 1000, nextToken })),
        listAll<any>(nextToken => client.models.Agreement.list({ filter: { storefrontListingId: { attributeExists: true } }, limit: 1000, nextToken })),
      ]);
      const status = p.status ? String(p.status) : null, q = String(p.q ?? '').trim().toLowerCase();
      const count = new Map<string, number>();
      for (const l of listings) count.set(l.storefrontId, (count.get(l.storefrontId) ?? 0) + 1);
      const paidStates = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED', 'DISPUTED'];
      const sales = new Map<string, { orders: number; value: number }>();
      for (const a of deals) {
        if (!a.recipientId || !paidStates.includes(a.status)) continue;
        const r = sales.get(a.recipientId) ?? { orders: 0, value: 0 };
        r.orders++; r.value += Number(a.amount ?? 0); sales.set(a.recipientId, r);
      }
      const owners = new Map<string, any>();
      const shown = stores.filter(st => (!status || st.status === status) && (!q || `${st.name} ${st.handle}`.toLowerCase().includes(q)))
        .sort((a, b) => String(b.createdAt ?? '').localeCompare(String(a.createdAt ?? ''))).slice(0, 300);
      for (const id of new Set(shown.map(st => st.ownerId))) owners.set(id, (await client.models.User.get({ id }).catch(() => ({ data: null }))).data);
      return {
        summary: Object.fromEntries(['DRAFT', 'LIVE', 'PAUSED', 'SUSPENDED'].map(s => [s, stores.filter(st => st.status === s).length])),
        stores: shown.map(st => ({ id: st.id, name: st.name, handle: st.handle, status: st.status, city: st.city ?? null, createdAt: st.createdAt,
          seller: maskUser(owners.get(st.ownerId), false), ownerId: st.ownerId, listings: count.get(st.id) ?? 0, views: st.views ?? 0,
          orders: sales.get(st.ownerId)?.orders ?? 0, salesValue: sales.get(st.ownerId)?.value ?? 0 })),
      };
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
      const hist = await listAll<any>(nextToken => client.models.StatusHistory.listByEntity({ entityId: a.id }, { nextToken }));
      const { data: msgs } = await client.models.AgreementMessage.messagesByAgreement({ agreementId: a.id }, { limit: 200 });
      // For a payout held on a name mismatch: the two names staff must compare. The verified name is personal data,
      // so it needs the audited reveal; the bank's name for the seller's own account is shown to payout staff.
      let payoutNameCheck: any = null;
      if (a.payoutHoldReason === 'NAME_MISMATCH' && a.recipientAccountNumber && a.recipientBankCode && can(role, 'payout.retry', overrides)) {
        const { data: d } = await client.models.PayoutDestination.get({ accountNumber: a.recipientAccountNumber, bankCode: a.recipientBankCode });
        const u: any = r?.data;
        if (d && d.userId === a.recipientId) payoutNameCheck = { bankName: (d as any).bankResolvedName ?? null, bank: d.bankName, accountLast4: d.accountNumber.slice(-4),
          verifiedName: reveal && u ? (u.kycTier === 'BUSINESS' ? u.businessName : `${u.legalFirstName ?? u.firstName ?? ''} ${u.legalLastName ?? u.lastName ?? ''}`.trim()) : null };
      }
      // What payout staff need to free a held payout: whether one is waiting, and the seller's saved accounts to choose from.
      let payoutHeld: any = null;
      if (a.payoutHold && can(role, 'payout.retry', overrides) && await payoutWaiting(client, a)) {
        const accounts = a.recipientId ? await sellerPayoutAccounts(client, a.recipientId) : [];
        payoutHeld = { accounts: accounts.map(d => ({ bank: d.bankName, bankCode: d.bankCode, last4: String(d.accountNumber).slice(-4),
          current: d.accountNumber === a.recipientAccountNumber && d.bankCode === a.recipientBankCode })) };
      }
      // A payout waiting only because the seller's bank account is new: when it ends, so payout staff can ask to end it early.
      let newBankWait: any = null;
      if (!a.payoutHold && a.recipientAccountNumber && a.recipientBankCode && can(role, 'payout.retry', overrides) && await payoutWaiting(client, a)) {
        const { data: d } = await client.models.PayoutDestination.get({ accountNumber: a.recipientAccountNumber, bankCode: a.recipientBankCode });
        const wait = newBankWaitFor(r?.data as any, d, Date.now(), false, await onlyBank(client, a.recipientId, d));
        if (wait && 'until' in wait) newBankWait = { until: wait.until, bank: d!.bankName, last4: String(d!.accountNumber).slice(-4) };
      }
      const refunds = a.status === 'RELEASED' && can(role, 'refund.issue', overrides)
        ? await listAll<any>(nextToken => client.models.Refund.refundsByAgreement({ agreementId: a.id }, { nextToken })) : [];
      const retryableRefunds = refunds.filter(row => row.status === 'FAILED' && row.flutterwaveRefundId &&
        String(row.id).startsWith(`REF-${a.id}-SPLIT`) &&
        !refunds.some(retry => retry.id === `${row.id}-RETRY`))
        .map(row => ({ id: row.id, amount: row.amount, retryRequested: String(row.lastUpdatedBy ?? '').startsWith('REFUND_RETRY_APPROVED:') }));
      return { agreement: a, buyer: maskUser(s?.data, reveal), seller: maskUser(r?.data, reveal), history: hist, chat: msgs, payoutNameCheck, payoutHeld, retryableRefunds, newBankWait };
    },
    async disputes() {
      const data = await listAll<any>(nextToken => p.status
        ? client.models.Dispute.listDisputeByStatus({ status: p.status }, { nextToken })
        : client.models.Dispute.list({ limit: 200, nextToken }));
      return data.map(d => ({ id: d.id, agreementId: d.agreementId, reason: d.reason, status: d.status, stage: d.stage, priority: d.priority, isLateClaim: d.isLateClaim, respondBy: d.respondBy, assigneeName: d.assigneeName, createdAt: d.createdAt }));
    },
    async dispute() {
      const { data: d } = await client.models.Dispute.get({ id: p.id });
      if (!d) fail('NOT_FOUND');
      const { data: ev } = await client.models.DisputeEvidence.evidenceByDispute({ disputeId: d.id });
      const { data: msgs } = await client.models.DisputeMessage.messagesByDispute({ disputeId: d.id });
      const { data: a } = await client.models.Agreement.get({ id: d.agreementId });
      const { data: events } = a?.activeShipmentId ? await client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: a.activeShipmentId }) : { data: [] as any[] };
      // The IMEI or VIN the seller recorded, and the buyer's check of it at handover (null when none was added).
      const itemIdentity = await itemIdentityForStaff(client, d.agreementId);
      return { dispute: d, agreement: a, evidence: ev, messages: msgs, deliveryEvents: events, chain: verifyChain(events), itemIdentity };
    },
    async avaOperations() {
      return avaStaffReview(client, sub, 'OPERATIONS', p.question, undefined, { money: can(role, 'payout.retry', overrides) || can(role, 'refund.issue', overrides),
        disputes: canViewAdmin(role, 'disputes', overrides), support: can(role, 'support.reply', overrides) });
    },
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
      await writeStaffAudit(client, { actorId: sub, actorName: me.name, action: 'copilot.dispute', targetType: 'Dispute', targetId: p.id, createdAt: new Date().toISOString() }, { required: true });
      return disputeCopilot(client, p.id, p.question);
    },
    /** Pay codes waiting for a person: live photo against the code asked for, copies, price and reports. */
    async payCodes() { return payCodeQueue(client); },
    // Notices posted for every customer, newest first: what is showing now and what was shown in the last two weeks.
    async serviceNotices() {
      const since = new Date(Date.now() - 14 * 86_400_000).toISOString();
      const rows = (await listAll<any>(nextToken => client.models.ServiceNotice.list({ limit: 200, nextToken })))
        .filter(n => (n.endsAt ?? '') >= since)
        .sort((a, b) => String(b.startsAt).localeCompare(String(a.startsAt)));
      const names = new Map<string, string>();
      for (const id of new Set(rows.flatMap(n => [n.createdById, n.endedById]).filter(Boolean))) {
        const staff = (await client.models.StaffMember.get({ id }).catch(() => ({ data: null as any }))).data;
        names.set(id, staff?.name ?? 'Staff');
      }
      return { limits: RULES.serviceNotices, rows: rows.map(n => ({ id: n.id, kind: n.kind, title: n.title, body: n.body, startsAt: n.startsAt, endsAt: n.endsAt, endedAt: n.endedAt ?? null,
        live: noticeIsLive(n), postedBy: names.get(n.createdById) ?? null, endedBy: n.endedById ? names.get(n.endedById) ?? null : null })) };
    },
    async kycQueue() {
      const ids = await listAll<any>(nextToken => client.models.IdentityVerification.identityVerificationsByStatus({ status: 'MANUAL_REVIEW' }, { nextToken }));
      const biz: any[] = [];
      for (const status of ['SUBMITTED', 'UNDER_REVIEW'] as const) biz.push(...await listAll<any>(nextToken => client.models.BusinessVerification.businessVerificationsByStatus({ status }, { nextToken })));
      // Locked customers cannot try again until someone unlocks them, so they are listed here with the queue.
      const locks = (await listAll<any>(nextToken => client.models.IdentityLock.list({ limit: 500, nextToken })))
        .filter(l => l.lockedAt && (!l.unlockedAt || l.unlockedAt < l.lockedAt));
      const locked = await Promise.all(locks.map(async l => ({ userId: l.id, lockedAt: l.lockedAt, user: maskUser((await client.models.User.get({ id: l.id })).data, reveal) })));
      return { identity: ids.map(v => ({ ...v, ninHash: undefined })), business: biz, locked };
    },
    /** Identity integrity: customer accounts that share one phone, and accounts still without a verified ID. */
    async integrityCases() {
      const users = await listAll<any>(nextToken => client.models.User.list({ limit: 1000, nextToken }));
      const staffIds = new Set((await listAll<any>(nextToken => client.models.StaffMember.list({ limit: 500, nextToken }))).map(s => s.id));
      const show = (u: any) => maskUser(u, reveal);
      return { limit: BULK_LIMIT, devices: deviceClusters(users, staffIds, show), legacy: legacyAccounts(users, staffIds, show) };
    },
    async deliveries() {
      const out: any = {};
      // Everything still open, plus failed deliveries (they need staff) and riders waiting for their fee.
      for (const st of ['CREATED', 'BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'ISSUE', 'FAILED'] as const) {
        const { data } = await client.models.Shipment.shipmentsByStatus({ status: st }, { limit: 200 });
        out[st] = data.map(s => ({ id: s.id, agreementId: s.agreementId, method: s.method, kind: kindOf(s), courierName: courierName(s), issueOpenAt: (s as any).issueOpenAt ?? null, status: s.status, provider: s.provider, busCompany: s.busCompany, destinationPark: s.destinationPark, waybillNumber: s.waybillNumber, riderName: s.riderName, riderPhone: reveal ? s.riderPhone : maskPhone(s.riderPhone), lastLocationAt: s.lastLocationAt, lastEventAt: s.updatedAt, hasPackingVideo: !!s.packingVideoKey, createdAt: s.createdAt }));
      }
      // Days couriers are not moving, soonest first. Kept two weeks back because an open delivery may still span them.
      const since = new Date(Date.now() - 14 * 86_400_000).toISOString().slice(0, 10);
      const days = await listAll<any>(nextToken => client.models.NonDeliveryDay.list({ filter: { date: { ge: since } }, limit: 500, nextToken }));
      out.nonDeliveryDays = days.map(d => ({ id: d.id, date: d.date, state: d.state, reason: d.reason })).sort((a, b) => `${a.date}${a.state}`.localeCompare(`${b.date}${b.state}`));
      return out;
    },
    async shipment() {
      const { data: s } = await client.models.Shipment.get({ id: p.id });
      if (!s) fail('NOT_FOUND');
      const { data: events } = await client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: s.id });
      // Extra courier bills recorded against this delivery, and who each one was put on.
      const owed = s.sellerId ? await listAll<any>(nextToken => client.models.FeeRecovery.feeRecoveriesBySeller({ sellerId: s.sellerId! }, { limit: 200, nextToken })) : [];
      const sellerCharges = owed.filter(r => r.id.startsWith(`DCH-${s.id}-`)).map(r => ({ kind: String(r.reason ?? '').replace('DELIVERY_', ''), amount: r.amount, status: r.status, at: r.createdAt }));
      const { data: deal } = await client.models.Agreement.get({ id: s.agreementId });
      const charges = { seller: sellerCharges, buyerTotal: (deal as any)?.deliveryChargesBuyer ?? 0, buyerTaken: (deal as any)?.deliveryChargesTaken ?? 0, buyerPaidDelivery: (deal as any)?.deliveryFee ?? 0 };
      return { shipment: { ...s, kind: kindOf(s), courierName: courierName(s), handoverCodeHash: undefined, riderPhone: reveal ? s.riderPhone : maskPhone(s.riderPhone) }, events, chain: verifyChain(events), charges };
    },
    async support() {
      const rows = await listAll(nextToken => client.models.SupportThread.supportThreadsByStatus({ status: p.status ?? 'WAITING_HUMAN' }, { limit: 200, nextToken }));
      const shown = rows.filter(t => p.channel === 'WHATSAPP' ? t.channel === 'WHATSAPP' : t.channel !== 'WHATSAPP');
      // Level perk: Gold and Platinum customers are answered first. A person who can't be read is simply not priority.
      const users = new Map<string, any>();
      for (const id of new Set(shown.map(t => t.userId).filter(Boolean))) {
        users.set(id, (await client.models.User.get({ id }).catch(() => ({ data: null }))).data);
      }
      return supportQueue(shown, users);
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
      // A new surname on a bank check (admin-action bankCheck.decideName): the check and its proof file, for the decision.
      return Promise.all((data ?? []).map(async (e: any) => {
        if (!String(e.id ?? '').startsWith('BANK-NAME-')) return e;
        const { data: bc } = await client.models.BankCheck.get({ id: String(e.id).slice('BANK-NAME-'.length) });
        return bc ? { ...e, bankCheck: { id: bc.id, status: bc.status, outcome: (bc as any).outcome ?? null, proofKey: (bc as any).proofKey ?? null, bankName: bc.bankName ?? null, last4: bc.senderAccountLast4 ?? null, senderAccountName: bc.senderAccountName ?? null } } : e;
      }));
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
      const now = new Date().toISOString();
      // A request nobody decided within its 24 hours can no longer be approved, so it is not listed as waiting.
      const approvals = (await listAll<any>(nextToken => client.models.ApprovalRequest.approvalsByStatus({ status: 'PENDING' }, { nextToken })))
        .filter(a => !a.expiresAt || a.expiresAt > now);
      // Roles & permissions (read-only): the same table the server checks on every call.
      const roles = Object.fromEntries((Object.keys(ROLE_PERMISSIONS) as (keyof typeof ROLE_PERMISSIONS)[]).map(r => [r, [...ROLE_PERMISSIONS[r]]]));
      // What the reader may give: the console offers only these roles and permissions, by the rules admin-action
      // applies (shared/admin-permissions.ts). Rights from temporary access never count; a preview offers the
      // previewed role's (and can change nothing anyway).
      const actor = { role, permanent: scope.preview ? overrides : security.permanent };
      return { staff: staff.map(s => ({ ...s, grants: staffGrants(actor, s.role, s.id === sub) })), approvals, roles,
        secondAdmin: [...DUAL_APPROVAL].sort(), inviteRoles: inviteRoles(actor) };
    },
    async myApprovals() {
      const { data } = await client.models.ApprovalRequest.approvalsByRequester({ requestedById: sub }, { sortDirection: 'DESC', limit: 50 });
      const now = new Date().toISOString();
      return data.filter(a => a.status === 'APPROVED' || a.status === 'PENDING' || a.status === 'REJECTED')
        .map(a => (a.status !== 'REJECTED' && a.expiresAt && a.expiresAt <= now ? { ...a, status: 'EXPIRED' as const } : a));
    },
    async audit() {
      if (!can(role, 'audit.read', overrides)) fail('FORBIDDEN');
      if (p.actorId) return (await client.models.AdminAuditLog.auditByActor({ actorId: p.actorId }, { sortDirection: 'DESC', limit: 300 })).data;
      // There is no index across all staff by time, so the whole log is read and the newest 300 kept.
      const all = await listAll<any>(nextToken => client.models.AdminAuditLog.list({ limit: 1000, nextToken }));
      return all.sort((a, b) => String(b.createdAt ?? '').localeCompare(String(a.createdAt ?? ''))).slice(0, 300);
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
        const offShiftCount = actual.filter(l => l.offShift === true || offShift(s.shift, new Date(l.createdAt!), s.timeZone)).length;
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
