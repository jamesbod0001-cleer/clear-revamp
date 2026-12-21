import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, PutCommand, QueryCommand } from '@aws-sdk/lib-dynamodb';
import { canViewAdmin } from './admin-view-permissions';
import type { Role } from './admin-permissions';

/**
 * Admin-Overview live activity: one short line per notable change, written by the change stream (publish-live-change)
 * into the overview aggregate table (scope FEED, kept 7 days) and read newest first. Lines carry no names, phone
 * numbers, addresses or messages: a deal code, a store's public handle, an amount, a status.
 * Each line names the console view that shows its record, so a reader only gets lines that view would show them.
 */
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}), { marshallOptions: { removeUndefinedValues: true } });
export const FEED_CATEGORIES = ['TRANSACTIONS', 'PAYMENTS', 'STOREFRONTS', 'SIGNUP_ID', 'SUPPORT', 'RISK', 'STAFF'] as const;
export type FeedCategory = typeof FEED_CATEGORIES[number];
export type FeedItem = { cat: FeedCategory; view: string; text: string; target?: string | null; amount?: number | null };
const KEEP_DAYS = 7;
export type FeedLine = { at: string; cat: string; view: string; text: string; target: string | null; amount: number | null };

const words = (s: unknown) => String(s ?? '').replace(/_/g, ' ').toLowerCase();
const changed = (row: any, previous: any, field = 'status') => !!row?.id && row[field] !== previous?.[field];
const created = (row: any, previous: any) => !!row?.id && !previous?.id;
const DEAL_STATUS: Record<string, string> = {
  AWAITING_RECIPIENT: 'sent, waiting for the other side', AWAITING_FUNDING: 'accepted, waiting for payment', FUNDED: 'paid and held',
  IN_PROGRESS: 'in progress', READY_FOR_RELEASE: 'ready to release', PROCESSING_RELEASE: 'paying the seller', RELEASED: 'released to the seller',
  CANCELLED: 'cancelled', REJECTED: 'declined', DISPUTED: 'disputed',
};

/** The line for one change, or null when the change is not worth a line (drafts, edits that keep the status). */
export function feedItem(kind: string, row: any, previous: any = {}): FeedItem | null {
  const r = row ?? {};
  switch (kind) {
    case 'Agreement':
      if (!changed(r, previous) || r.status === 'DRAFT' || !DEAL_STATUS[r.status]) return null;
      return { cat: 'TRANSACTIONS', view: 'transaction', target: r.id, amount: Number(r.amount ?? 0) || null, text: `Deal ${r.shortCode ?? ''} ${DEAL_STATUS[r.status]}`.replace(/\s+/g, ' ') };
    case 'Transaction':
      if (!changed(r, previous) || !['SUCCESSFUL', 'FAILED'].includes(r.status)) return null;
      return { cat: 'PAYMENTS', view: 'transaction', target: r.agreementId, amount: Number(r.amount ?? 0) || null,
        text: r.status === 'SUCCESSFUL' ? `Payment received by ${words(r.paymentMethodType ?? 'payment')}` : `Payment failed (${words(r.paymentMethodType ?? 'unknown method')})` };
    case 'Payout':
      if (!changed(r, previous) || !['SUCCESSFUL', 'FAILED'].includes(r.status)) return null;
      return { cat: 'PAYMENTS', view: 'transaction', target: r.agreementId, amount: Number(r.amount ?? 0) || null, text: r.status === 'SUCCESSFUL' ? 'Payout sent to a seller' : 'Payout failed' };
    case 'Refund':
      if (!changed(r, previous) || !['SUCCESSFUL', 'FAILED'].includes(r.status)) return null;
      return { cat: 'PAYMENTS', view: 'transaction', target: r.agreementId, amount: Number(r.amount ?? 0) || null, text: r.status === 'SUCCESSFUL' ? 'Refund paid to a buyer' : 'Refund failed' };
    case 'Storefront':
      if (!changed(r, previous)) return null;
      return { cat: 'STOREFRONTS', view: 'stores', target: r.ownerId, text: created(r, previous) ? `New store started: ${r.handle}` : `Store ${r.handle} is now ${words(r.status)}` };
    case 'User':
      return created(r, previous) ? { cat: 'SIGNUP_ID', view: 'customers', target: r.id, text: 'New account created' } : null;
    case 'IdentityVerification':
      if (!changed(r, previous) || !['VERIFIED', 'FAILED', 'MANUAL_REVIEW'].includes(r.status)) return null;
      return { cat: 'SIGNUP_ID', view: 'kycQueue', target: r.userId,
        text: r.status === 'VERIFIED' ? 'ID verified' : r.status === 'FAILED' ? `ID check failed (${words(r.failureReason ?? 'no reason given')})` : 'ID check needs a person to review it' };
    case 'BusinessVerification':
      if (!changed(r, previous)) return null;
      return { cat: 'SIGNUP_ID', view: 'kycQueue', target: r.userId, text: `Business check ${words(r.status)}` };
    case 'SupportThread':
      if (!changed(r, previous) || !['WAITING_HUMAN', 'RESOLVED'].includes(r.status)) return null;
      return { cat: 'SUPPORT', view: 'support', target: r.id,
        text: r.status === 'WAITING_HUMAN' ? `Customer waiting for a person (${r.channel === 'WHATSAPP' ? 'WhatsApp' : 'in the app'})` : 'Support chat resolved' };
    case 'Dispute':
      if (created(r, previous)) return { cat: 'SUPPORT', view: 'disputes', target: r.id, text: `Dispute opened: ${words(r.reason)}`.slice(0, 120) };
      if (!changed(r, previous) || !['RESOLVED', 'DISMISSED'].includes(r.status)) return null;
      return { cat: 'SUPPORT', view: 'disputes', target: r.id, text: r.status === 'DISMISSED' ? 'Dispute dismissed' : `Dispute decided: ${words(r.decision ?? 'resolved')}` };
    case 'ExceptionCase':
      return created(r, previous) ? { cat: 'RISK', view: 'exceptions', target: r.id, text: `Problem flagged: ${words(r.kind)} (${words(r.severity ?? 'normal')})` } : null;
    case 'RiskAssessment':
      return created(r, previous) ? { cat: 'RISK', view: 'riskAssessments', target: r.id, text: `Risk review queued (${words(r.band ?? 'unrated')})` } : null;
    case 'StaffMember':
      if (created(r, previous)) return { cat: 'STAFF', view: 'team', target: r.id, text: 'Staff member added' };
      if (r.role !== previous?.role && r.role) return { cat: 'STAFF', view: 'team', target: r.id, text: `Staff role changed to ${words(r.role)}` };
      return changed(r, previous) ? { cat: 'STAFF', view: 'team', target: r.id, text: `Staff member ${words(r.status)}` } : null;
    case 'ApprovalRequest':
      if (created(r, previous)) return { cat: 'STAFF', view: 'team', target: r.id, text: `Second-admin approval asked for: ${r.action}` };
      return changed(r, previous) && ['APPROVED', 'REJECTED'].includes(r.status) ? { cat: 'STAFF', view: 'team', target: r.id, text: `Approval ${words(r.status)}: ${r.action}` } : null;
    default: return null;
  }
}

/** Saves the line for a stream change. Same stream record → same key, so a retried batch writes it once. */
export async function recordFeed(kind: string, row: any, previous: any, eventId: string, atSeconds?: number, store: any = db, table = process.env.OVERVIEW_AGGREGATE_TABLE) {
  const item = feedItem(kind, row, previous);
  if (!item || !table || !eventId) return;
  const atMs = Number.isFinite(atSeconds) && atSeconds! > 0 ? atSeconds! * 1000 : Date.now();
  const at = new Date(atMs).toISOString();
  await store.send(new PutCommand({ TableName: table, Item: { scope: 'FEED', bucket: `${at}#${eventId}`, at, ...item, expiresAt: Math.floor(atMs / 1000) + KEEP_DAYS * 86400 } }));
}

/** Newest lines first, only those whose view this reader may open, optionally one category. */
export async function readFeed(role: Role, overrides: Record<string, boolean> | null | undefined, category: string | undefined, store: any = db,
  table = process.env.OVERVIEW_AGGREGATE_TABLE, now = Date.now(), limit = 80) {
  if (!table) return { items: [] as FeedLine[], keptDays: KEEP_DAYS, partial: false };
  if (category && !FEED_CATEGORIES.includes(category as FeedCategory)) throw new Error('INVALID_CATEGORY|Choose a category from the list.');
  const from = new Date(now - KEEP_DAYS * 86400000).toISOString();
  const rows: any[] = [];
  let key: any, pages = 0;
  do {
    const r = await store.send(new QueryCommand({ TableName: table, KeyConditionExpression: '#scope = :scope AND #bucket >= :from', ExpressionAttributeNames: { '#scope': 'scope', '#bucket': 'bucket' },
      ExpressionAttributeValues: { ':scope': 'FEED', ':from': from }, ScanIndexForward: false, ExclusiveStartKey: key }));
    rows.push(...r.Items ?? []); key = r.LastEvaluatedKey;
  } while (key && ++pages < 10);
  const items = rows.filter(r => (!category || r.cat === category) && canViewAdmin(role, r.view, overrides))
    .sort((a, b) => String(b.bucket).localeCompare(String(a.bucket))).slice(0, limit)
    .map((r): FeedLine => ({ at: r.at, cat: r.cat, view: r.view, text: r.text, target: r.target ?? null, amount: r.amount ?? null }));
  return { items, keptDays: KEEP_DAYS, partial: !!key };
}

/**
 * Deals that came through WhatsApp. Agreements carry no field for where they were made, so the WhatsApp assistant
 * marks each deal it creates (CREATED) or a buyer joins and pays in chat (JOINED) here: scope WADEAL in the overview
 * aggregate table, kept with the totals. Deals made before this marker existed are not listed.
 */
export async function recordWhatsAppDeal(dealId: string, how: 'CREATED' | 'JOINED', store: any = db, table = process.env.OVERVIEW_AGGREGATE_TABLE, now = Date.now()) {
  if (!table || !dealId) return;
  const at = new Date(now).toISOString();
  await store.send(new PutCommand({ TableName: table, Item: { scope: 'WADEAL', bucket: `${dealId}#${how}`, dealId, how, at } }));
}
export async function readWhatsAppDeals(store: any = db, table = process.env.OVERVIEW_AGGREGATE_TABLE, cap = 2000) {
  if (!table) return { marks: [] as { dealId: string; how: string; at: string }[], partial: false };
  const marks: any[] = [];
  let key: any;
  do {
    const r = await store.send(new QueryCommand({ TableName: table, KeyConditionExpression: '#scope = :scope', ExpressionAttributeNames: { '#scope': 'scope' }, ExpressionAttributeValues: { ':scope': 'WADEAL' }, ExclusiveStartKey: key }));
    marks.push(...r.Items ?? []); key = r.LastEvaluatedKey;
  } while (key && marks.length < cap);
  return { marks: marks.map(m => ({ dealId: m.dealId, how: m.how, at: m.at })), partial: !!key };
}
