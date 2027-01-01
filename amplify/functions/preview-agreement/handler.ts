import { Amplify } from 'aws-amplify';
import { shownRating } from '../shared/rating-summary';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/preview-agreement';
import type { Schema } from '../../data/resource';
import { checkLinkOtp, linkOtpEligible } from '../shared/link-otp';
import { riderPodLinkStatus } from '../shared/rider-pod';
import { callerIp } from '../shared/email-signup';
import { withinRateLimit } from '../shared/rate-limit';
import { waiverStands } from '../shared/level-perks';
import { knownBankName } from '../shared/bank-names';
import { listAll } from '../shared/list-all';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

/**
 * SECURITY FIX — minimal preview.
 * Before: anyone with the short code got full names, exact amount, description and the
 * recipient's BANK NAME + ACCOUNT NUMBER. Now:
 *  • not the invited number → first name + last initial, category, amount RANGE, trust, masked lock
 *  • invited number (signed in, phone matches) → full details (bank account still masked to last 4)
 *  • revoked / expired / single-use already accepted → "no longer available"
 * Return-type changes: add lockedToMasked, isInvitee, amountRange to AgreementPreview custom type.
 *
 * Who may see a shared deal (owner decision, 30 Dec 2026). Refusals are "CODE|sentence", as LINK_LOCKED_TO_OTHER_NUMBER,
 * and carry nothing about the deal:
 *  • accepted, and the caller is not on it (signed in or not) → LINK_ALREADY_USED, "already been accepted"
 *  • pays into a bank account the buyer named, signed out → SIGN_IN_TO_CHECK
 *  • the same, signed in without that account saved in their own name → DEAL_NOT_FOR_YOU, naming only the bank and the
 *    account's last four digits so its real owner knows to add it
 * The two people on a deal, and the bank account's owner, see it as before.
 */
const mask = (p?: string | null) => (p && p.length > 7 ? p.slice(0, 7) + ' ••• ' + p.slice(-4) : null);
const range = (n: number) => {
  const step = n >= 1e6 ? 1e5 : n >= 1e5 ? 1e4 : 1e3;
  const lo = Math.floor(n / step) * step, hi = lo + step;
  const f = (v: number) => (v >= 1e6 ? '₦' + (v / 1e6).toFixed(1) + 'm' : '₦' + Math.round(v / 1e3) + 'k');
  return f(lo) + '–' + f(hi);
};

const OPEN = ['AWAITING_RECIPIENT', 'AWAITING_FUNDING'];
const ENDED = ['DRAFT', 'CANCELLED', 'REJECTED'];
const refuse = (code: string, sentence: string): never => { const e = new Error(`${code}|${sentence}`); e.name = code; throw e; };

/**
 * Someone has taken this deal up: the seller accepted a buyer's offer (or is choosing delivery to accept it), a buyer
 * joined a seller's request, or it has been paid or gone further. A deal that ended without that is not.
 */
export function dealAccepted(item: any): boolean {
  const status = String(item.status ?? '');
  if (ENDED.includes(status)) return false;
  if (item.acceptedAt) return true;
  if (!OPEN.includes(status)) return true;
  if (item.initiatorRole === 'SENDER') return status !== 'AWAITING_RECIPIENT';
  // A seller's request: a buyer other than the seller is on it.
  return item.initiatorRole === 'RECIPIENT' && !!item.senderId && item.senderId !== item.initiatorId && !!item.participants?.includes(item.senderId);
}

/** An open buyer's offer that pays only into the bank account the buyer named (payoutLocked). */
export function paysNamedAccount(item: any): boolean {
  const acct = String(item.recipientAccountNumber ?? '');
  return !!item.payoutLocked && item.initiatorRole === 'SENDER' && item.status === 'AWAITING_RECIPIENT' && !item.acceptedAt
    && acct.length >= 4 && acct !== 'PENDING' && !!item.recipientBankCode;
}

export const handler: Schema['getAgreementPreview']['functionHandler'] = async (event) => {
  const { shortCode } = event.arguments;
  const callerId = (event.identity as any)?.sub as string | undefined;

  const { data: rows, errors } = await client.models.Agreement.listAgreementByShortCode({ shortCode });
  if (errors) throw new Error('Failed to read agreement data.');
  const item = rows?.[0];
  // Same message for "not found" and "unavailable" so codes can't be probed.
  const unavailable = () => { throw new Error('This link is no longer available.'); };
  if (!item) return unavailable();
  const isParticipant = !!callerId && !!item.participants?.includes(callerId);
  const publicRiderPod = !callerId && await riderPodLinkStatus(client, item) === 'GENUINE';
  if (item.paymentLinkId && item.acceptBy && !isParticipant) return unavailable();
  if (item.linkRevokedAt) return unavailable();
  // Taken up already: anyone not on the deal learns only that, and has nothing to accept or decline.
  if (!isParticipant && !publicRiderPod && dealAccepted(item)) refuse('LINK_ALREADY_USED', 'This deal has already been accepted.');
  if (!publicRiderPod && item.linkExpiresAt && new Date(item.linkExpiresAt) < new Date()) return unavailable();
  if (!OPEN.includes(item.status ?? '')) {
    if (!isParticipant && !publicRiderPod) return unavailable();
  }

  // Pay to a bank account: the deal is for whoever owns the account the buyer named, which can only be checked once
  // they have signed in. The buyer who made it (on the deal) sees it as before.
  const namedAccount = paysNamedAccount(item);
  const ownerOnly = namedAccount && !isParticipant && item.initiatorId !== callerId;
  let access: 'SIGN_IN_TO_CHECK' | 'DEAL_NOT_FOR_YOU' | null = ownerOnly && !callerId ? 'SIGN_IN_TO_CHECK' : null;

  // The caller, the named account and the deal's maker don't depend on each other: read together. The account is read
  // once and used again for the full view below; the maker is shown on every view but the rider's proof page.
  const readNamed = namedAccount && !access;
  const [me, named, initiator] = await Promise.all([
    callerId ? client.models.User.get({ id: callerId }).then(r => r.data) : Promise.resolve(null),
    readNamed
      ? client.models.PayoutDestination.get({ accountNumber: item.recipientAccountNumber!, bankCode: item.recipientBankCode! }).then(r => {
        // Unread, the account's owner can't be told from anyone else: try again rather than turn them away.
        if (r.errors?.length && ownerOnly) refuse('LOOKUP_FAILED', 'We couldn’t load this just now. Please try again.');
        return r.data ?? null;
      })
      : Promise.resolve(null),
    publicRiderPod ? Promise.resolve(null) : client.models.User.get({ id: item.initiatorId }).then(r => r.data),
  ]);
  const callerPhone: string | null = me?.phoneNumber ?? null;
  if (ownerOnly && callerId && named?.userId !== callerId) access = 'DEAL_NOT_FOR_YOU';
  // Locked means locked to a number: a link with no invited number is open to whoever has it.
  const forwardableBuyerInvite = item.initiatorRole === 'SENDER' && item.status === 'AWAITING_RECIPIENT' && !item.acceptedAt;
  let isInvitee = !publicRiderPod && ((forwardableBuyerInvite && !!callerId) || !item.linkLocked || !item.invitedPhone || (!!callerPhone && callerPhone === item.invitedPhone) || isParticipant);
  // A code texted to the invited number unlocks the invitee's view in the page, signed in or not.
  const unlockCode = (event.arguments as any).unlockCode;
  if (!access && !isInvitee && unlockCode != null) {
    if (!linkOtpEligible(item) || !(await checkLinkOtp(item.id, unlockCode))) throw new Error('WRONG_CODE|That code is wrong or has expired. Send a new one.');
    isInvitee = true;
  }

  // Anyone holding the link can load this page, so one visitor may only add a few rows an hour to a live deal.
  const visitor = callerId ?? callerIp((event as any).request?.headers?.['x-forwarded-for']) ?? 'unknown';
  const countOpen = async () => {
    if (!(await withinRateLimit('linkOpen', `${item.id}:${visitor}`, 12, 3600).catch(() => false))) return;
    // A counter and a log row: neither reads the other, so they are written together.
    await Promise.all([
      client.models.Agreement.update({ id: item.id, linkOpenCount: (item.linkOpenCount ?? 0) + 1 }),
      client.models.LinkEvent.create({
        agreementId: item.id, type: isInvitee || access ? 'OPENED' : callerId ? 'BLOCKED_WRONG_NUMBER' : 'OPENED',
        actorId: callerId, participants: item.participants ?? [], createdAt: new Date().toISOString(),
      }),
    ]);
  };
  // What the full view shows. These three don't depend on each other (or on the open being counted), so they are read
  // together, alongside the counting: the page opens well inside the function's time limit.
  const readDetails = () => Promise.all([
    readNamed ? Promise.resolve(named)
    : item.recipientAccountNumber && item.recipientBankCode
      ? client.models.PayoutDestination.get({ accountNumber: item.recipientAccountNumber, bankCode: item.recipientBankCode }).then(r => r.data)
      : Promise.resolve(null),
    item.disbursementType === 'MILESTONES'
      // Every page: Milestone has no agreementId index, so this is a filtered scan, and one page of 100 rows scanned
      // (not 100 matches) left stages out once the table grew past it.
      ? listAll<any>(nextToken => client.models.Milestone.list({ filter: { agreementId: { eq: item.id } }, nextToken }))
      : Promise.resolve(undefined),
    // The seller's recorded IMEI or VIN: the invited buyer sees it before paying. Best effort; none shows nothing.
    client.models.ItemIdentity.get({ id: item.id }).then(r => r.data).catch(() => null),
  ] as const);
  const [, details] = await Promise.all([countOpen(), isInvitee && !access && !publicRiderPod ? readDetails() : Promise.resolve(null)]);

  if (access === 'SIGN_IN_TO_CHECK') refuse(access, 'Someone wants to pay you through Cleer. Sign in to see if this deal is for you.');
  if (access === 'DEAL_NOT_FOR_YOU') {
    // Only the bank and the last four digits (as namedPayout tells anyone signed in): enough for the account's real
    // owner to know it, nothing about the deal.
    const bank = String(named?.bankName ?? '').trim() || knownBankName(item.recipientBankCode);
    const account = `${bank || 'a bank account'} ••••${String(item.recipientAccountNumber).slice(-4)}`;
    refuse(access, `This deal isn’t for you. It pays into ${account}. If that’s your account, add it as a payout bank in your own name, then open the link again.`);
  }

  if (publicRiderPod) {
    return {
      shortCode: item.shortCode,
      amount: 0,
      currency: item.currency,
      description: '',
      category: item.category,
      status: item.status,
      initiatorRole: item.initiatorRole,
      disbursementType: item.disbursementType,
      isInvitee: false,
      fundsSecured: true,
    } as any;
  }

  const initiatorPreview = initiator ? { id: initiator.id, firstName: initiator.firstName, lastName: (initiator.lastName ?? '').slice(0, 1) + '.' } : null;

  const active = initiator && !['FROZEN', 'CLOSED', 'PAUSED', 'SUSPENDED'].includes(initiator.accountStatus ?? '');
  const stars = active ? shownRating(initiator) : { rating: null, ratings: null };
  const trustFacts = { initiatorTrust: active ? initiator.trustScore ?? null : null, initiatorCompleted: active ? initiator.completedCount ?? 0 : null,
    initiatorRating: stars.rating, initiatorRatings: stars.ratings,
    initiatorVerified: !!active && ['NIN', 'BUSINESS'].includes(initiator.kycTier ?? ''),
    fundsSecured: ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(item.status ?? '') || (item.initiatorRole === 'SENDER' && item.status === 'AWAITING_RECIPIENT' && !!item.fundedAt) };
  if (!isInvitee) {
    // A signed-in wrong number is told so; someone signed out must log in before seeing any details.
    if (callerId) throw new Error('LINK_LOCKED_TO_OTHER_NUMBER|This agreement is for a different phone number.');
    return {
      shortCode: item.shortCode, status: item.status, category: item.category, currency: item.currency,
      amount: 0, description: '', disbursementType: item.disbursementType,
      initiatorRole: item.initiatorRole, initiator: initiatorPreview,
      amountRange: range(item.amount), lockedToMasked: mask(item.invitedPhone), isInvitee: false, ...trustFacts,
    } as any;
  }

  const [payout, ms, identity] = details!;
  let bank: { bankName?: string | null; accountName?: string | null; last4?: string | null } = {};
  // Anyone signed in can open a buyer's offer that was forwarded, so someone not yet on the deal sees only the bank
  // and the last four digits: enough to decide, not the name on the seller's account.
  if (payout) bank = { bankName: payout.bankName, accountName: isParticipant ? payout.accountName : null, last4: payout.accountNumber.slice(-4) };
  const milestones = ms?.map((m: any) => ({ id: m.id, name: m.name, amount: m.amount, order: m.order, status: m.status, expectedReleaseDate: m.expectedReleaseDate }));
  return {
    itemIdKind: identity?.kind ?? null, itemIdValue: identity?.value ?? null, itemIdValue2: identity?.value2 ?? null,
    shortCode: item.shortCode, amount: item.amount, currency: item.currency, category: item.category,
    feeBearer: item.feeBearer ?? 'SENDER', feeWaived: waiverStands(item), deliveryFee: (item as any).deliveryFee ?? null,
    deliveryChoice: (item as any).deliveryChoice ?? null,
    // The seller has said where a courier collects from, so the invited buyer can see a price before accepting.
    deliveryParcelKg: parcelKg((item as any).deliveryParcel),
    courierAvailable: item.initiatorRole === 'RECIPIENT' && !!(item as any).deliveryPickup && !(item as any).deliveryFeeState,
    deliveryArea: (item as any).deliveryDropoffArea ?? null, deliveryAddressGiven: !!(item as any).deliveryDropoff, goodsDestination: item.goodsDestination ?? null,
    description: item.description, status: item.status, initiatorRole: item.initiatorRole,
    disbursementType: item.disbursementType, expectedReleaseDate: item.expectedReleaseDate,
    initiator: initiatorPreview,
    recipientBankName: bank.bankName ?? null, recipientAccountName: bank.accountName ?? null,
    recipientAccountNumber: item.recipientAccountNumber === 'PENDING' ? 'PENDING' : bank.last4 ? '••••' + bank.last4 : null, // never the full number
    milestones,
    // A price the invited seller proposed and the buyer has not answered yet; or a new price the buyer agreed to.
    proposedAmount: (item as any).proposedAmount != null && !item.acceptedAt && !!callerId && (item as any).proposedById === callerId ? Number((item as any).proposedAmount) : null,
    proposedByMe: !!callerId && (item as any).proposedById === callerId && !item.acceptedAt,
    priceAgreed: !!(item as any).priceAgreedAt && !item.acceptedAt,
    lockedToMasked: mask(item.invitedPhone), isInvitee: true, ...trustFacts,
  } as any;
};

/** The parcel weight the buyer's courier price was worked out for, so the seller can confirm it when accepting. */
function parcelKg(raw: unknown): number | null {
  try { const p = typeof raw === 'string' ? JSON.parse(raw) : raw; return p && (p as any).weightKg > 0 ? (p as any).weightKg : null; } catch { return null; }
}
