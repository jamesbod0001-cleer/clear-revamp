import { listAll } from '../list-all';

type Row = Record<string, any>;
export type Role = 'buyer' | 'seller';
export type DealAction = 'accept' | 'decline' | 'pay' | 'remind' | 'track' | 'problem' | 'release' | 'receipt' | 'agent' | 'cantsend' | 'askcancel' | 'agreecancel' | 'refusecancel';

/** Plain words for each deal status, the same everywhere in chat. */
export const STATUS_WORDS: Record<string, string> = {
  DRAFT: 'Draft', AWAITING_RECIPIENT: 'Waiting to be accepted', AWAITING_FUNDING: 'Waiting for payment',
  FUNDED: 'Paid · held by Cleer', IN_PROGRESS: 'Paid · in progress', READY_FOR_RELEASE: 'Delivered · ready to release',
  PROCESSING_RELEASE: 'Releasing payment', RELEASED: 'Completed', CANCELLED: 'Cancelled', REJECTED: 'Declined',
  DISPUTED: 'Problem reported',
};
const STATUS_ICON: Record<string, string> = {
  AWAITING_RECIPIENT: '⏳', AWAITING_FUNDING: '💳', FUNDED: '🛡️', IN_PROGRESS: '🚚', READY_FOR_RELEASE: '📦',
  PROCESSING_RELEASE: '💸', RELEASED: '🎉', CANCELLED: '🚫', REJECTED: '🚫', DISPUTED: '⚠️',
};
const OPEN = new Set(['AWAITING_RECIPIENT', 'AWAITING_FUNDING', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'DISPUTED']);

export const naira = (n: unknown) => `₦${Math.round(Number(n) || 0).toLocaleString('en-NG')}`;
export const roleOf = (a: Row, userId: string): Role | null => a.senderId === userId ? 'buyer' : a.recipientId === userId ? 'seller' : null;

/** The customer's deals, open ones first, newest first. Each side comes from its own index. */
export async function dealsFor(client: any, userId: string, limit = 10): Promise<Row[]> {
  const [asSeller, asBuyer] = await Promise.all([
    listAll<Row>(nextToken => client.models.Agreement.agreementsBySellerAndDate({ recipientId: userId }, { sortDirection: 'DESC', limit: 100, nextToken })),
    listAll<Row>(nextToken => client.models.Agreement.agreementsByBuyerAndDate({ senderId: userId }, { sortDirection: 'DESC', limit: 100, nextToken })),
  ]);
  const seen = new Map<string, Row>();
  for (const a of [...asSeller, ...asBuyer]) if (a?.id && a.status !== 'DRAFT' && roleOf(a, userId)) seen.set(a.id, a);
  return [...seen.values()]
    .sort((x, y) => Number(OPEN.has(y.status)) - Number(OPEN.has(x.status)) || String(y.createdAt).localeCompare(String(x.createdAt)))
    .slice(0, limit);
}

/** Only what the customer can sensibly do next, by status and side. Money steps are links, never chat actions. */
export function nextActions(a: Row, role: Role): DealAction[] {
  switch (a.status) {
    case 'AWAITING_RECIPIENT':
      return a.initiatorRole === 'SENDER' ? (role === 'seller' ? ['accept', 'decline'] : ['remind']) : (role === 'buyer' ? ['accept', 'decline'] : ['remind']);
    case 'AWAITING_FUNDING': return role === 'buyer' ? ['pay', 'decline'] : ['remind'];
    case 'FUNDED': {
      // A request to cancel is waiting: the one who asked waits, the other answers it.
      if (a.cancelRequestStatus === 'PENDING') {
        const asker: Role = a.cancelRequestedById && a.cancelRequestedById === a.senderId ? 'buyer' : 'seller';
        return role === asker ? ['track', 'problem'] : ['agreecancel', 'refusecancel', 'problem'];
      }
      return role === 'seller' ? ['track', 'cantsend', 'problem'] : ['track', 'askcancel', 'problem'];
    }
    case 'IN_PROGRESS': return ['track', 'problem'];
    case 'READY_FOR_RELEASE': return role === 'buyer' ? ['release', 'problem'] : ['track', 'problem'];
    // The seller's "You've been paid" alert goes out at PROCESSING_RELEASE, with a Get receipt button.
    case 'PROCESSING_RELEASE': case 'RELEASED': return ['receipt'];
    case 'DISPUTED': return ['agent'];
    default: return [];
  }
}

/** Deals with a receipt (the app's own rule): what More → Receipts lists, and where a Get receipt tap works. */
export const RECEIPT_STATUSES = new Set(['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED']);

export const ACTION_TITLES: Record<DealAction, string> = {
  accept: 'Accept deal', decline: 'Decline', pay: 'Pay now', remind: 'Send a reminder', track: 'Track delivery',
  problem: 'Report a problem', release: 'Confirm & release', receipt: 'Get receipt', agent: 'Talk to the team',
  // Prototype v2: after payment and before sending, either side may ask the other to cancel (the app's cancel rules).
  // The seller's button reads "I can't send this", the buyer's "Cancel my order"; the other side agrees or keeps the deal.
  cantsend: 'I can’t send this', askcancel: 'Cancel my order', agreecancel: 'Agree to cancel', refusecancel: 'Keep the deal',
};

export function dealLine(a: Row, userId: string) {
  const role = roleOf(a, userId);
  return { title: `${a.shortCode} · ${naira(a.amount)}`.slice(0, 24),
    description: `${role === 'buyer' ? 'Buying' : 'Selling'}: ${String(a.description ?? '').slice(0, 40)} · ${STATUS_WORDS[a.status] ?? a.status}`.slice(0, 72) };
}

const shortDate = (iso: string) => {
  const d = new Date(`${String(iso).slice(0, 10)}T12:00:00Z`);
  return Number.isNaN(d.getTime()) ? String(iso) : d.toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' });
};

/** A deal laid out like the deal card in the app. */
export function dealSummary(a: Row, userId: string) {
  const role = roleOf(a, userId);
  const lines = [
    `*${String(a.description ?? '').slice(0, 120) || 'Deal'}*`,
    `${a.shortCode} · ${role === 'buyer' ? 'You are buying' : 'You are selling'}`,
    '',
    `Amount: *${naira(a.amount)}*`,
    `Status: ${STATUS_ICON[a.status] ?? ''} ${STATUS_WORDS[a.status] ?? a.status}`.replace('  ', ' '),
  ];
  if (a.expectedReleaseDate) lines.push(`Expected by: ${shortDate(a.expectedReleaseDate)}`);
  return lines.join('\n');
}
