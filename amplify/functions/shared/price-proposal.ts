import { RULES } from './rules';
import { fail } from './auth.utils';
import { createActivityRecord } from './activity.utils';
import { assertWithinLimit } from './limits';
import { updateAgreementIf } from './conditional-update';
import { cleanUserText } from './product-requests';

/**
 * A seller invited to a buyer's offer can propose a different price instead of only accepting or declining.
 * The buyer agrees (the deal's price changes, and the seller then accepts as usual) or keeps their price.
 * Nothing is paid until the seller accepts, so no money, reservation or fee exists yet to adjust.
 */

export const PROPOSAL_RULES = { minAmount: RULES.minDealAmount, maxAmount: 1_000_000_000, answerWindowMs: RULES.cancellation.priceProposalAnswerMs, noteMax: 200 };

const iso = (ms = Date.now()) => new Date(ms).toISOString();
/** ₦480,000, or ₦480,000.50 when there are kobo: how people write prices in a message. */
const money = (n: number) => '₦' + Number(n).toLocaleString('en-NG', { minimumFractionDigits: Number.isInteger(Number(n)) ? 0 : 2, maximumFractionDigits: 2 });
const SHORT_CODE = /^[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$/;

async function byShortCode(client: any, code: string) {
  if (!SHORT_CODE.test(code)) fail('LINK_UNAVAILABLE', 'This link is not available.');
  const found = await client.models.Agreement.listAgreementByShortCode({ shortCode: code });
  if (found.errors?.length) fail('LOOKUP_FAILED');
  const a = found.data?.[0];
  if (!a) fail('LINK_UNAVAILABLE', 'This link is not available.');
  return a;
}

const firstNameOf = (u: any) => {
  const f = String(u?.legalFirstName ?? u?.firstName ?? '').trim();
  return f && f !== 'Pending' ? f : null;
};

/** Why this deal's price cannot be changed by a proposal, or null when it can. */
export function proposalRefusal(a: any): string | null {
  if (a.initiatorRole !== 'SENDER' || a.status !== 'AWAITING_RECIPIENT') return 'This deal is no longer waiting for the seller.';
  if (a.acceptedAt) return 'This deal has already been accepted.';
  if (a.disbursementType !== 'ONE_TIME') return 'Only a one-payment deal can have its price changed.';
  if (a.paymentLinkId || a.storefrontListingId || a.serviceKind || a.payoutLocked) return 'This deal’s price is fixed.';
  if (a.deliveryFeeState || Number(a.deliveryFee ?? 0) > 0) return 'This deal already includes a delivery price. Decline it with your price instead.';
  if (a.linkRevokedAt || (a.linkExpiresAt && Date.parse(a.linkExpiresAt) <= Date.now())) return 'This link has expired.';
  return null;
}

/** The invited seller proposes a price. Only the number the deal was sent to can, so a forwarded link cannot. */
export async function proposePrice(client: any, sub: string, p: any) {
  const a = await byShortCode(client, String(p?.shortCode ?? '').trim());
  if (a.initiatorId === sub) fail('CANNOT_PROPOSE_OWN', 'You made this deal.');
  const refused = proposalRefusal(a);
  if (refused) fail('PRICE_FIXED', refused);
  if (a.recipientId && a.recipientId !== sub) fail('LINK_ASSIGNED_TO_OTHER_ACCOUNT', 'This deal was sent to another Cleer account.');
  const { data: me } = await client.models.User.get({ id: sub });
  if (!me) fail('USER_NOT_FOUND');
  if (a.linkLocked && a.invitedPhone && (me.isPhoneVerified === false || me.phoneNumber !== a.invitedPhone)) {
    fail('LINK_LOCKED_TO_OTHER_NUMBER', 'Only the person this deal was sent to can propose a price.');
  }
  const amount = Math.round(Number(p?.amount));
  if (!Number.isFinite(amount) || amount < PROPOSAL_RULES.minAmount || amount > PROPOSAL_RULES.maxAmount) {
    fail('INVALID_AMOUNT', `Enter a price of at least ${money(PROPOSAL_RULES.minAmount)}.`);
  }
  if (amount === Math.round(Number(a.amount))) fail('SAME_PRICE', 'That is the price already offered. Accept it instead.');
  // Both sides must be able to take the new price, before the buyer is asked.
  await assertWithinLimit(client, sub, amount);
  await assertWithinLimit(client, a.initiatorId, amount);
  const note = cleanUserText(p?.note, PROPOSAL_RULES.noteMax) || null;
  const now = Date.now();
  // The buyer gets time to answer; the unanswered-offer sweep waits for it.
  const acceptBy = iso(Math.max(now + PROPOSAL_RULES.answerWindowMs, Date.parse(a.acceptBy ?? '') || 0));
  const written = await updateAgreementIf(client, {
    id: a.id, proposedAmount: amount, proposedById: sub, proposedAt: iso(now), proposalNote: note, acceptBy, lastUpdatedBy: sub,
  }, { and: [{ status: { eq: 'AWAITING_RECIPIENT' } }, { amount: { eq: a.amount } }, { or: [{ acceptedAt: { attributeExists: false } }, { acceptedAt: { attributeType: '_null' } }] }] });
  if (!written) fail('CHANGED', 'This deal just changed. Open the link again.');
  const who = firstNameOf(me) ?? 'The seller';
  await createActivityRecord(client, a.initiatorId, 'AGREEMENT', `${who} proposed ${money(amount)}`,
    `You offered ${money(a.amount)} for “${a.description ?? ''}”. ${who} asks for ${money(amount)}${note ? `: “${note}”` : '.'} Agree to the new price or keep yours. You haven’t paid anything.`,
    a.id, money(amount), a.description).catch(() => null);
  return { ok: true, proposedAmount: amount };
}

/** The buyer answers: agree (the price changes) or keep their price. The seller still accepts as usual afterwards. */
export async function answerPriceProposal(client: any, sub: string, p: any) {
  const id = String(p?.agreementId ?? '');
  if (!/^[A-Za-z0-9-]{1,64}$/.test(id)) fail('NOT_FOUND', 'Agreement not found.');
  const { data: a } = await client.models.Agreement.get({ id });
  if (!a || a.initiatorId !== sub || a.senderId !== sub) fail('NOT_FOUND', 'Agreement not found.');
  if (a.proposedAmount == null || !a.proposedAt) fail('NO_PROPOSAL', 'There is no price to answer.');
  const refused = proposalRefusal(a);
  if (refused) fail('PRICE_FIXED', refused);
  const agree = p?.agree === true;
  const proposed = Number(a.proposedAmount);
  if (agree) await assertWithinLimit(client, sub, proposed);
  const clear = { proposedAmount: null, proposedById: null, proposedAt: null, proposalNote: null };
  const written = await updateAgreementIf(client, {
    id: a.id, ...clear, ...(agree ? { amount: proposed, priceAgreedAt: iso() } : {}), lastUpdatedBy: sub,
  }, { and: [{ status: { eq: 'AWAITING_RECIPIENT' } }, { proposedAt: { eq: a.proposedAt } }, { amount: { eq: a.amount } }] });
  if (!written) fail('CHANGED', 'This deal just changed. Pull to refresh.');
  const { data: me } = await client.models.User.get({ id: sub }).catch(() => ({ data: null }));
  const who = firstNameOf(me) ?? 'The buyer';
  // The seller is not on the deal yet, so the notice opens the link they were sent.
  const target = `link:${a.shortCode}`;
  await createActivityRecord(client, a.proposedById, 'AGREEMENT',
    agree ? `${who} agreed to ${money(proposed)}` : `${who} kept ${money(a.amount)}`,
    agree
      ? `${who} agreed to pay ${money(proposed)} for “${a.description ?? ''}”. Open the deal and tap Accept to finish. ${who} pays through Cleer next.`
      : `${who} would like to keep ${money(a.amount)} for “${a.description ?? ''}”. You can accept that price or decline.`,
    target, money(agree ? proposed : a.amount), a.description).catch(() => null);
  return { ok: true, amount: agree ? proposed : a.amount };
}

/** What the deal page shows about a pending proposal (buyer side). */
export const proposalView = (a: any) => a?.proposedAmount != null && a.proposedAt && a.status === 'AWAITING_RECIPIENT' && !a.acceptedAt
  ? { proposedAmount: Number(a.proposedAmount), proposedAt: a.proposedAt, proposalNote: a.proposalNote ?? null }
  : { proposedAmount: null, proposedAt: null, proposalNote: null };

/** The link target a seller's notice carries: `link:<shortCode>`. */
export const linkTarget = (entityId: unknown) => typeof entityId === 'string' ? /^link:([A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4})$/.exec(entityId)?.[1] ?? null : null;
