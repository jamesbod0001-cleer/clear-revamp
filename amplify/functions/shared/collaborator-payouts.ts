import { createHash } from 'node:crypto';
import { fail } from './auth.utils';
import { updateAgreementIf } from './conditional-update';
import { feeShares } from './level-perks';
import { deliveryFeeOf, itemAmountOf } from './rules';
import { listAll } from './list-all';
import { sellerPayoutDestination } from './seller-checkout';

type Share = { id: string; name: string; percent: number };
export const maxCollaborators = 5;
const maxCollaboratorPercent = 90;
const minTransferKobo = 10_000;

function sharesOf(value: string | null | undefined): Share[] {
  if (value == null) return [];
  const shares: Share[] = JSON.parse(value);
  if (!Array.isArray(shares) || shares.length > maxCollaborators ||
    shares.some(p => typeof p?.id !== 'string' || !p.id || typeof p.name !== 'string' ||
      !Number.isInteger(p.percent) || p.percent < 1) ||
    new Set(shares.map(p => p.id)).size !== shares.length ||
    shares.reduce((total, p) => total + p.percent, 0) > maxCollaboratorPercent) {
    throw new Error('Invalid collaborator payout plan');
  }
  return shares;
}

export const collaboratorIsVerified = (u: any) => u?.isPhoneVerified === true &&
  (u?.kycTier === 'NIN' || u?.kycTier === 'BUSINESS') && !!u.legalFirstName && !!u.legalLastName &&
  u.accountStatus !== 'FROZEN' && u.accountStatus !== 'CLOSED';

export const maskedPayeeName = (u: { firstName?: string | null; lastName?: string | null }) =>
  `${u.firstName ?? ''} ${(u.lastName ?? '').slice(0, 1)}.`.trim();

export function isCollaboratorSettlement(agreement: any) {
  return !!agreement.collaboratorPayoutPlan && agreement.currency === 'NGN' &&
    agreement.disbursementType === 'ONE_TIME' && !agreement.serviceKind &&
    !/^SPLIT:/.test(agreement.statusReason ?? '');
}

/** Split the balance after the seller's agreed fee, with the rounding remainder staying with the seller. */
export function collaboratorPayoutAmounts(agreement: any) {
  const shares = sharesOf(agreement.collaboratorPayoutPlan);
  if (!shares.length) return [];
  if (!agreement.recipientId || shares.some(p => p.id === agreement.recipientId || p.id === agreement.senderId)) {
    throw new Error('Invalid collaborator payout parties');
  }
  // Sellers share the item price only. Any courier fee in the escrow is not theirs; the fee share is on the whole escrow.
  const net = Math.round((itemAmountOf(agreement) - feeShares(agreement.amount, agreement.feeBearer, agreement.feeWaived).seller) * 100);
  if (!Number.isSafeInteger(net)) throw new Error('Invalid collaborator payout amount');
  const parts = shares.map(p => ({ ...p, kobo: Math.floor(net * p.percent / 100) }));
  const remaining = net - parts.reduce((sum, p) => sum + p.kobo, 0);
  const shipping = agreement.deliveryFeeState === 'SELLER_SHIPS' && agreement.activeShipmentId ? deliveryFeeOf(agreement) : 0;
  const seller = { id: agreement.recipientId as string, percent: 100 - shares.reduce((sum, p) => sum + p.percent, 0), kobo: remaining + Math.round(shipping * 100) };
  return [seller, ...parts].map(p => ({ id: p.id, percent: p.percent, amount: p.kobo / 100, meetsMinimum: p.kobo >= minTransferKobo }));
}

export const collaboratorPayoutReference = (agreementId: string, payeeId: string, attempt: number) =>
  `COL-${createHash('sha256').update(JSON.stringify([agreementId, payeeId])).digest('hex').slice(0, 28)}${attempt > 0 ? `-R${attempt}` : ''}`;

export function collaboratorPayoutsComplete(agreement: any, payouts: any[]) {
  const expected = collaboratorPayoutAmounts(agreement);
  return isCollaboratorSettlement(agreement) && expected.length > 1 && expected.every(p =>
    payouts.some(row => !row.milestoneId && row.payeeId === p.id && row.status === 'SUCCESSFUL'));
}

const canEdit = (a: any) => a?.currency === 'NGN' && a.disbursementType === 'ONE_TIME' && !a.serviceKind &&
  a.senderId && a.senderId !== a.recipientId &&
  ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(a.status) && !a.settlementRevision && !a.payoutHold && !a.autoReleaseBlocked;

export async function sellerSplitPayout(
  client: any, sub: string, input: any, action: string,
  authenticate: (sub: string, password: unknown, totp: unknown) => Promise<void>,
) {
  if (typeof input.agreementId !== 'string') fail('INVALID_REQUEST');
  const { data: a, errors } = await client.models.Agreement.get({ id: input.agreementId });
  if (errors?.length) fail('SPLIT_UNAVAILABLE', 'We could not check this deal. Try again.');
  if (!a || a.recipientId !== sub) fail('NOT_FOUND', 'Only the seller can manage split payouts.');
  let shares = sharesOf(a.collaboratorPayoutPlan);
  const view = (agreement: any, rows: Share[]) => ({
    canEdit: !!canEdit(agreement),
    shares: rows.map(p => ({ ...p })),
    amounts: collaboratorPayoutAmounts(agreement),
  });
  if (action === 'splitPayoutDetails') {
    const payouts = !shares.length ? [] : await listAll<any>(nextToken =>
      client.models.Payout.list({ filter: { agreementId: { eq: a.id } }, nextToken }));
    return { ...view(a, shares), payoutHold: !!a.payoutHold, disputeSplit: /^SPLIT:/.test(a.statusReason ?? ''),
      shares: shares.map(p => {
        const rows = payouts.filter(r => r.payeeId === p.id);
        return { ...p, status: ['SUCCESSFUL', 'PENDING', 'FAILED'].find(status => rows.some(r => r.status === status)) };
      }),
    };
  }

  if (!canEdit(a)) fail('SPLIT_LOCKED', 'You can change shares after payment and before payout starts.');
  await authenticate(sub, input.password, input.totp);
  if (action === 'removeSplitPayee') {
    if (!shares.some(p => p.id === input.payeeId)) fail('NOT_FOUND', 'This person is no longer on the deal.');
    shares = shares.filter(p => p.id !== input.payeeId);
  } else {
    if (!Number.isInteger(input.percent) || input.percent < 1 || input.percent > maxCollaboratorPercent) {
      fail('INVALID_SHARE', 'Enter a share between 1% and 90%.');
    }
    if (typeof input.phone !== 'string' || !/^\+234[789]\d{9}$/.test(input.phone)) fail('INVALID_PHONE', 'Enter a Nigerian mobile number.');
    const { data: matches, errors } = await client.models.User.userByPhone({ phoneNumber: input.phone });
    if (errors?.length) fail('SPLIT_UNAVAILABLE', 'We could not check this phone number. Try again.');
    const payees = (matches ?? []).filter(collaboratorIsVerified);
    const u = payees.length === 1 ? payees[0] : null;
    const ineligible = () => fail('PAYEE_UNAVAILABLE', 'Choose a verified Cleer user with a payout bank account. The buyer cannot be added.');
    if (!u || [sub, a.senderId].includes(u.id)) return ineligible();
    if (maskedPayeeName(u) !== input.expectedName) fail('PAYEE_CHANGED', 'The name for this number changed. Check the phone number again.');
    if (!(await sellerPayoutDestination(client, u.id))) return ineligible();
    shares = [...shares.filter(p => p.id !== u.id), { id: u.id, name: maskedPayeeName(u), percent: input.percent }];
    if (shares.length > maxCollaborators || shares.reduce((sum, p) => sum + p.percent, 0) > maxCollaboratorPercent) {
      fail('SHARE_LIMIT', 'You can add up to 5 people. Their shares must add up to 90% or less.');
    }
  }
  const plan = shares.length ? JSON.stringify(shares) : null;
  const next = { ...a, collaboratorPayoutPlan: plan };
  if (collaboratorPayoutAmounts(next).some(p => !p.meetsMinimum)) {
    fail('SHARE_TOO_SMALL', 'Everyone, including you, must get at least ₦100 after the payment fee.');
  }
  if (!await updateAgreementIf(client, { id: a.id, collaboratorPayoutPlan: plan, lastUpdatedBy: sub },
    { status: { eq: a.status }, recipientId: { eq: sub },
      ...(a.collaboratorPayoutPlan == null ? { or: [{ collaboratorPayoutPlan: { attributeExists: false } },
        { collaboratorPayoutPlan: { attributeType: '_null' } }] } : { collaboratorPayoutPlan: { eq: a.collaboratorPayoutPlan } }) })) {
    fail('CHANGED', 'This deal changed. Open split payouts again and try again.');
  }
  return view(next, shares);
}
