import { AdminGetUserCommand, ListUsersCommand, type CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { isContactClaim } from './contact-claims';
import { listAll } from './list-all';
import { attemptDecision, isLocked, type IdentityLockRow } from './identity-attempts';

/**
 * One place for support staff to see why a customer is stuck: signing in, ID verification and deliveries.
 * Read only. Each section says what is wrong in plain words and which fix applies; the fixes are admin actions.
 */
type Row = Record<string, any>;
const newest = (a: Row, b: Row) => String(b.createdAt ?? '').localeCompare(String(a.createdAt ?? ''));

/** What the customer saw, in words support can repeat to them. */
export const IDENTITY_REASONS: Record<string, string> = {
  NIN_NOT_FOUND: 'The ID number was not found. Ask them to check the 11 digits.',
  ...{ FACE_NOT_DETECTED: 'No face was found in the selfie. A retake: this did not count against them.', MULTIPLE_FACES: 'More than one face was in the selfie. A retake: this did not count against them.' },
  BVN_NOT_FOUND: 'The BVN was not found. Ask them to check the 11 digits.',
  NIN_IN_USE: 'This NIN is already verified on another Cleer account.',
  BVN_IN_USE: 'This BVN is already verified on another Cleer account.',
  IDENTITY_IN_USE: 'This person is already verified on another Cleer account.',
  NAME_MISMATCH: 'The name on the ID does not match the profile name.',
  FACE_MISMATCH: 'The selfie did not match the ID photo.',
  FACE_MATCH_REVIEW: 'The selfie match was borderline, so it went to review.',
  LIVENESS_FAILED: 'The selfie failed the liveness check (photo of a photo or screen, or poor light).',
  FACE_NOT_DETECTED: 'No face was found in the selfie.',
  MULTIPLE_FACES: 'More than one face was in the selfie.',
  UNDERAGE: 'The ID shows the person is under 18.',
  DOB_UNVERIFIED: 'The date of birth on the ID could not be read.',
  IDENTITY_LINK_REQUIRED: 'Old rule: a BVN check passed but was refused because it carried no NIN. This did not count against them.',
  FACE_CHECK_UNAVAILABLE: 'The ID was found, but the automatic selfie comparison failed. A reviewer compares the selfie with the ID photo.',
  POSSIBLE_DUPLICATE: 'The same name and date of birth is verified on another account. A reviewer decides.',
  REJECTED_BY_REVIEW: 'A reviewer rejected the check.',
  RESET_BY_OPS: 'Staff cleared this verification.',
  REVOKED_BY_REVIEW: 'Staff revoked this verification.',
  ATTEMPT_LIMIT: 'Daily attempts were used up, so it went to review.',
  ALREADY_IN_REVIEW: 'An earlier attempt is still waiting for review.',
  PROVIDER_ERROR: 'The ID service was down. This did not count against them.',
};

export function describeAccess(cognitoUser: Row | null, profile: Row | null) {
  const attrs: Record<string, string> = Object.fromEntries((cognitoUser?.UserAttributes ?? cognitoUser?.Attributes ?? []).map((a: any) => [a.Name, a.Value]));
  const mfa: string[] = cognitoUser?.UserMFASettingList ?? [];
  const phoneVerified = attrs.phone_number_verified === 'true', emailVerified = attrs.email_verified === 'true';
  const status = cognitoUser?.UserStatus ?? 'NOT_FOUND', enabled = cognitoUser ? cognitoUser.Enabled !== false : null;
  const accountStatus = profile?.accountStatus ?? 'ACTIVE';
  const problems: { code: string; text: string; fix?: string }[] = [];
  if (!cognitoUser) problems.push({ code: 'NO_LOGIN', text: 'There is no sign-in account for this customer.' });
  else {
    if (['FROZEN', 'SUSPENDED', 'CLOSED'].includes(accountStatus)) {
      problems.push({ code: 'RESTRICTED', text: `The account is ${accountStatus.toLowerCase()}${profile?.suspendedUntil ? ` until ${profile.suspendedUntil.slice(0, 10)}` : ''}, so sign-in is blocked on purpose.`, fix: accountStatus === 'CLOSED' ? undefined : 'user.unfreeze' });
    } else if (enabled === false) problems.push({ code: 'DISABLED', text: 'Sign-in is switched off for this account.', fix: 'user.unfreeze' });
    if (status === 'UNCONFIRMED') problems.push({ code: 'UNCONFIRMED', text: 'They never finished sign-up: the code sent to their phone or email was not entered.' });
    if (['RESET_REQUIRED', 'FORCE_CHANGE_PASSWORD'].includes(status)) problems.push({ code: 'RESET_PENDING', text: 'A password reset is waiting. They must use "Forgot password" with the code they received.', fix: 'access.resetPassword' });
    if (!phoneVerified && !emailVerified) problems.push({ code: 'NO_VERIFIED_CONTACT', text: 'Neither phone nor email is verified, so no reset code can reach them.' });
    if (mfa.length) problems.push({ code: 'MFA_ON', text: `Two-step sign-in is on (${mfa.map(m => m === 'SOFTWARE_TOKEN_MFA' ? 'authenticator app' : 'SMS').join(', ')}). If they lost that phone or app, clear it.`, fix: 'access.clearMfa' });
  }
  return { status, enabled, accountStatus, suspendedUntil: profile?.suspendedUntil ?? null, phoneVerified, emailVerified,
    mfa: mfa.map(m => m === 'SOFTWARE_TOKEN_MFA' ? 'AUTHENTICATOR' : 'SMS'),
    canSendReset: !!cognitoUser && (phoneVerified || emailVerified) && !['FROZEN', 'SUSPENDED', 'CLOSED'].includes(accountStatus) && enabled !== false,
    lastChangedAt: cognitoUser?.UserLastModifiedDate ? new Date(cognitoUser.UserLastModifiedDate).toISOString() : null,
    createdAt: cognitoUser?.UserCreateDate ? new Date(cognitoUser.UserCreateDate).toISOString() : null, problems };
}

export function describeIdentity(rows: Row[], lock: IdentityLockRow & { unlockedBy?: string | null } | null, claims: number, profile: Row | null, now = Date.now()) {
  const attempts = [...rows].sort(newest).map(r => ({ id: r.id, idType: r.idType ?? 'NIN', status: r.status, reason: r.failureReason ?? null,
    reasonText: r.status === 'VERIFIED' ? 'Verified.' : IDENTITY_REASONS[r.failureReason ?? ''] ?? (r.failureReason ? String(r.failureReason) : null),
    reviewNote: r.reviewNote ?? null, createdAt: r.createdAt }));
  const decision = attemptDecision(rows, lock, now);
  const tier = profile?.kycTier ?? 'PHONE';
  const verified = tier === 'NIN' || tier === 'BUSINESS';
  const inReview = attempts.find(a => a.status === 'MANUAL_REVIEW') ?? null;
  const summary = verified ? `Verified (${tier === 'BUSINESS' ? 'business' : profile?.idType ?? 'NIN'}).`
    : decision.action === 'LOCKED' ? 'Locked after 5 failed attempts in 7 days. They cannot try again until someone unlocks it.'
    : inReview ? 'An attempt is waiting for a reviewer in ID & CAC. Approve or reject it there.'
    : decision.action === 'REVIEW' ? 'They used all 3 attempts in the last 24 hours. Check the attempts below; if the ID service was at fault, allow another try.'
    : decision.action === 'LOCK' ? 'Their next failed try will lock verification (5 failures in 7 days).'
    : attempts.length ? `Not verified. ${decision.attemptsLeft} attempt${decision.attemptsLeft === 1 ? '' : 's'} left today.` : 'Not started.';
  return { tier, verified, summary, locked: isLocked(lock), lockedAt: lock?.lockedAt ?? null, unlockedAt: lock?.unlockedAt ?? null,
    attemptsLeft: decision.action === 'ALLOW' ? decision.attemptsLeft : 0, decision: decision.action,
    inReviewId: inReview?.id ?? null, holdsIdClaim: claims > 0, attempts: attempts.slice(0, 20) };
}

const DELIVERY_STATUS: Record<string, string> = {
  CREATED: 'Not booked yet', BOOKED: 'Booked, waiting for pickup', PICKED_UP: 'Picked up', IN_TRANSIT: 'On the way', AT_PARK: 'At the bus park',
  OUT_FOR_DELIVERY: 'Out for delivery', DELIVERED: 'Delivered, waiting for the buyer to confirm', CONFIRMED: 'Delivered and confirmed',
  ISSUE: 'Problem reported', FAILED: 'Delivery failed', CANCELLED: 'Cancelled',
};
export function describeDeliveries(shipments: Row[], events: Map<string, Row[]>, agreements: Map<string, Row>, userId: string) {
  return [...shipments].sort(newest).map(s => {
    const ev = [...(events.get(s.id) ?? [])].sort(newest);
    const last = ev[0], issue = ev.find(e => ['ISSUE', 'FAILED', 'NOT_ARRIVED', 'MEETUP_LATE'].includes(e.type));
    const a = agreements.get(s.agreementId);
    const stale = last?.createdAt && !['DELIVERED', 'CONFIRMED', 'CANCELLED', 'FAILED'].includes(s.status) && Date.now() - Date.parse(last.createdAt) > 2 * 86_400_000;
    return { id: s.id, agreementId: s.agreementId, shortCode: a?.shortCode ?? null, role: a?.senderId === userId ? 'BUYER' : 'SELLER',
      status: s.status, statusText: s.issueOpenAt ? `${DELIVERY_STATUS[s.status] ?? s.status} · problem reported` : DELIVERY_STATUS[s.status] ?? s.status, method: s.method ?? null, provider: s.provider ?? null,
      riderName: s.riderName ?? null, waybillNumber: s.waybillNumber ?? null,
      lastEvent: last ? { type: last.type, note: last.note ?? null, at: last.createdAt } : null,
      issue: issue ? { type: issue.type, note: issue.note ?? null, at: issue.createdAt } : null,
      needsAttention: ['ISSUE', 'FAILED'].includes(s.status) || !!s.issueOpenAt || !!stale, stale: !!stale, createdAt: s.createdAt };
  });
}

export async function loadCustomerSupport(client: any, cognito: CognitoIdentityProviderClient, poolId: string, userId: string) {
  if (!/^[a-zA-Z0-9:_-]{1,128}$/.test(userId)) throw new Error('Invalid customer');
  const [profileRes, listed] = await Promise.all([
    client.models.User.get({ id: userId }),
    cognito.send(new ListUsersCommand({ UserPoolId: poolId, Filter: `sub = "${userId}"`, Limit: 1 })),
  ]);
  const profile = profileRes.data ?? null;
  const username = listed.Users?.[0]?.Username;
  const cognitoUser = username ? await cognito.send(new AdminGetUserCommand({ UserPoolId: poolId, Username: username })) : null;
  const [rows, lockRes, claims, agreements] = await Promise.all([
    listAll<Row>(nextToken => client.models.IdentityVerification.identityVerificationsByUser({ userId }, { nextToken })),
    client.models.IdentityLock.get({ id: userId }),
    listAll<Row>(nextToken => client.models.IdentityClaim.list({ filter: { userId: { eq: userId } }, limit: 500, nextToken })),
    listAll<Row>(nextToken => client.models.Agreement.list({ filter: { or: [{ senderId: { eq: userId } }, { recipientId: { eq: userId } }] }, limit: 200, nextToken })),
  ]);
  const byId = new Map(agreements.map(a => [a.id, a]));
  const shipments = (await Promise.all(agreements.slice(0, 100).map(a =>
    listAll<Row>(nextToken => client.models.Shipment.shipmentsByAgreement({ agreementId: a.id }, { nextToken }))))).flat();
  const events = new Map<string, Row[]>(await Promise.all(shipments.slice(0, 50).map(async s => [s.id,
    (await client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: s.id }, { limit: 100 })).data ?? []] as [string, Row[]])));
  return { userId, access: describeAccess(cognitoUser as any, profile), identity: describeIdentity(rows, lockRes.data ?? null, claims.filter(c => !isContactClaim(c)).length, profile),
    deliveries: describeDeliveries(shipments, events, byId, userId), snapshotAt: new Date().toISOString() };
}
