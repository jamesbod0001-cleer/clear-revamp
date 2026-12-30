import { commitVerifiedIdentity } from './identity-commit';
import { assessRiskCase } from './risk-learning';
import { createHash, randomUUID } from 'node:crypto';
import { fail } from './auth.utils';
import { hmac } from './limits';
import { listAll } from './list-all';
import { identityNamesMatch, nameMatchScore } from './name-match';
import { ageRejection, canonicalNin, identityEvidenceRejection, personClaimId, personKey, personVariantClaimId, personVariantKey } from './identity-policy';
import { promoteToNin } from './kyc.utils';
import type { IdentityProvider } from './providers/identity-provider';
import { DojahError, SELFIE_MATCH_THRESHOLD } from './providers/dojah';
import { attemptDecision, countsAgainstUser, lockIdentity, openAttemptReview } from './identity-attempts';
import { canonicalPhone } from './contact-claims';

const MAX_ATTEMPTS = 3;
const FACE_PASS = SELFIE_MATCH_THRESHOLD / 100;
const LEASE_MS = 60_000;
const isVerified = (user: any) => user.kycTier === 'NIN' || user.kycTier === 'BUSINESS';
const timestamp = () => new Date().toISOString();
const titleCase = (s: string) => s.trim().toLowerCase().replace(/\b\p{L}/gu, c => c.toUpperCase());

type Dependencies = {
  pepper: string;
  previousPepper?: string;
  readSelfie: (key: string) => Promise<Buffer>;
  /** Saves the register's photo beside the selfie for a reviewer. Optional: without it the review has the selfie only. */
  savePhoto?: (key: string, jpeg: Buffer) => Promise<void>;
  readOutcome?: (id: string) => Promise<any>;
  provider: () => Promise<IdentityProvider> | IdentityProvider;
  /**
   * Where this request's selfie must sit, when it is not the customer's own upload folder: the WhatsApp ID page saves
   * it for people who have never signed in to the app (verify-identity/handler.ts, trusted call only).
   */
  selfiePrefix?: string;
  alert: (code: string, status?: number, detail?: string) => void;
};

async function get(client: any, model: string, id: string) {
  const r = await client.models[model].get({ id });
  if (r.errors?.length) throw new Error(`${model} lookup failed`);
  return r.data;
}

async function changeLease(client: any, id: string, input: any, condition: any) {
  const r = await client.graphql({
    query: 'mutation ChangeLease($input: UpdateIdentityVerificationLeaseInput!, $condition: ModelIdentityVerificationLeaseConditionInput) { updateIdentityVerificationLease(input: $input, condition: $condition) { id } }',
    variables: { input: { id, ...input }, condition },
  });
  return !r.errors?.length && !!r.data?.updateIdentityVerificationLease?.id;
}

async function lease(client: any, id: string) {
  const token = randomUUID();
  const now = timestamp();
  const expiresAt = new Date(Date.now() + LEASE_MS).toISOString();
  const current = await get(client, 'IdentityVerificationLease', id);
  if (!current) {
    const created = await client.models.IdentityVerificationLease.create({ id, token, expiresAt });
    if (!created.errors?.length && created.data?.id) return token;
  } else if (current.expiresAt <= now && await changeLease(client, id, { token, expiresAt }, { expiresAt: { le: now } })) {
    return token;
  }
  fail('VERIFICATION_IN_PROGRESS', 'We’re still checking your identity. Wait a moment before trying again.');
}

export function identityProviderFailure(error: unknown, alert: Dependencies['alert']): never {
  const status = error instanceof DojahError ? error.status : undefined;
  const detail = error instanceof DojahError ? error.detail : error instanceof Error ? error.name : undefined;
  if (status === 400) fail('IDENTITY_BAD_INPUT', 'Check your ID number and take a clear photo in good light.');
  if (status === 401 || status === 403) alert('DOJAH_CONFIGURATION_ERROR', status, detail);
  else if (status === 402) alert('DOJAH_WALLET_LOW', status, detail);
  else alert('IDENTITY_PROVIDER_UNAVAILABLE', status, detail);
  fail('IDENTITY_SERVICE_BUSY', 'The ID service is busy. Please try again later.');
}

/**
 * The name the register holds, for the "under review" page to show beside the name on the account. Only when the
 * names differ and the selfie clearly matched the ID photo: that person is the holder and may see their own record.
 * A weaker face match gets nothing, so typing someone else's number never reveals their name.
 */
export function registerName(row: { status?: string | null; failureReason?: string | null; faceMatchScore?: number | null; legalFirstName?: string | null; legalLastName?: string | null }) {
  if (row.status !== 'MANUAL_REVIEW' || row.failureReason !== 'NAME_MISMATCH' || !((row.faceMatchScore ?? 0) >= FACE_PASS)) return {};
  if (!row.legalFirstName || !row.legalLastName) return {};
  return { legalFirstName: row.legalFirstName, legalLastName: row.legalLastName };
}

const IN_USE = new Set(['NIN_IN_USE', 'BVN_IN_USE', 'IDENTITY_IN_USE']);
/** True when this attempt showed the caller to be the holder of an ID that another account is verified with. */
export const isOwnDuplicate = (row: { status?: string | null; failureReason?: string | null; faceMatchScore?: number | null; livenessPassed?: boolean | null }) =>
  row.status === 'FAILED' && IN_USE.has(String(row.failureReason)) && (row.faceMatchScore ?? 0) >= FACE_PASS && row.livenessPassed !== false;

/** True while the account still has sign-up's placeholder name ("Pending Verification") or none at all. */
export function hasNoNameYet(user: { firstName?: string | null; lastName?: string | null } | null | undefined) {
  const first = (user?.firstName ?? '').trim(), last = (user?.lastName ?? '').trim();
  return (first === '' && last === '') || (first === 'Pending' && ['', 'V', 'Verification'].includes(last));
}

/** "+234 80• ••• 0519": enough for the holder to recognise their own number, and no more. */
export function maskPhone(phone: string) {
  const last = phone.slice(-4);
  return /^\+234\d{10}$/.test(phone) ? `+234 ${phone.slice(4, 6)}• ••• ${last}` : `${phone.slice(0, 3)} ••• ••• ${last}`;
}

/** The account an ID is already verified on, by the hashes kept for it, when that is not the caller's. */
export async function identityOwner(client: any, sub: string, hashes: (string | null | undefined)[]): Promise<string | null> {
  for (const hash of new Set(hashes.filter((h): h is string => !!h))) {
    const owner = await get(client, 'IdentityClaim', hash);
    if (owner && owner.userId !== sub) return owner.userId;
    const history = await listAll<any>(nextToken =>
      client.models.IdentityVerification.identityVerificationsByNinHash({ ninHash: hash }, { nextToken }));
    const other = history.find(v => v.userId !== sub && v.status === 'VERIFIED');
    if (other) return other.userId;
  }
  return null;
}

/**
 * The other account, for the "You already have a Cleer account" page: its number masked and the month it opened.
 * Only for someone whose selfie clearly matched the ID photo, because that person is the holder and the other
 * account is theirs. Anyone else gets nothing, so typing a stranger's number never shows that it is on Cleer.
 */
export async function otherAccountDetails(client: any, sub: string, row: Parameters<typeof isOwnDuplicate>[0], ownerId: string | null) {
  if (!ownerId || !isOwnDuplicate(row)) return {};
  const owner = await get(client, 'User', ownerId);
  const phone = canonicalPhone(owner?.phoneNumber);
  if (!owner || owner.accountStatus === 'CLOSED' || !phone) return {};
  const me = await get(client, 'User', sub);
  return { otherAccountPhone: maskPhone(phone), otherAccountSince: owner.createdAt ?? null, otherAccountSameNumber: canonicalPhone(me?.phoneNumber) === phone };
}

export async function verifyIdentityRequest(client: any, sub: string, input: { nin: string; selfieKey: string; idType?: string | null }, deps: Dependencies) {
  const idType = input.idType === 'BVN' ? 'BVN' : 'NIN';
  const identifier = input.nin.trim();
  if (!/^\d{11}$/.test(identifier)) fail(idType === 'BVN' ? 'INVALID_BVN' : 'INVALID_NIN', `${idType} must be 11 digits.`);
  if (!deps.pepper) throw new Error('Identity hash configuration is unavailable');
  const user = await get(client, 'User', sub);
  if (!user) fail('USER_NOT_FOUND');
  if (['FROZEN', 'CLOSED'].includes(user.accountStatus)) fail('ACCOUNT_RESTRICTED', 'Contact Cleer Support to verify this account.');
  const verified = (u: any) => ({ status: 'VERIFIED', legalFirstName: u.legalFirstName, legalLastName: u.legalLastName, attemptsLeft: 0 });
  if (isVerified(user)) return verified(user);
  const selfieFolder = deps.selfiePrefix ?? (user.identityId ? `kyc/${user.identityId}/` : null);
  if (!selfieFolder || !input.selfieKey.startsWith(selfieFolder) || input.selfieKey.includes('..')) fail('INVALID_SELFIE_KEY');

  const token = await lease(client, sub);
  try {
    const latest = await get(client, 'User', sub);
    if (latest && isVerified(latest)) return verified(latest);
    const now = Date.now();
    const since = new Date(now - 86_400_000).toISOString();
    const weekAgo = new Date(now - 7 * 86_400_000).toISOString();
    const week = await listAll<any>(nextToken => client.models.IdentityVerification.identityVerificationsByUser(
      { userId: sub, createdAt: { ge: weekAgo } }, { nextToken },
    ));
    const recent = week.filter(r => r.createdAt >= since);
    const lockRow = await get(client, 'IdentityLock', sub);
    const decision = attemptDecision(week, lockRow, now);
    const left = decision.action === 'ALLOW' ? decision.attemptsLeft : 0;
    const selfie = await deps.readSelfie(input.selfieKey);
    if (!selfie.length || selfie.length > 5 * 1024 * 1024) fail('IDENTITY_BAD_INPUT', 'Take a smaller, clear selfie and try again.');
    const presented = idType === 'BVN' ? `BVN:${identifier}` : identifier;
    const ninHash = hmac(presented, deps.pepper);
    const id = `IV-${hmac(JSON.stringify([sub, ninHash, createHash('sha256').update(selfie).digest('hex')]), deps.pepper)}`;
    const saved = deps.readOutcome ? await deps.readOutcome(id) : await get(client, 'IdentityVerification', id);
    const recordLivenessRisk = async () => {
      const caseId = `identity-liveness-${createHash('sha256').update(id).digest('hex')}`;
      try {
        if (!(await get(client, 'ExceptionCase', caseId))) {
          const result = await client.models.ExceptionCase.create({
            id: caseId, userId: sub, kind: 'IDENTITY_LIVENESS_FAILED', severity: 'MEDIUM',
            status: 'OPEN', summary: 'A selfie failed the liveness check.',
            suggestedAction: 'Review repeat attempts and check for other risk signals.',
            createdAt: timestamp(),
          });
          if (result.errors?.length || !result.data) throw new Error('Risk case could not be saved');
        }
        await assessRiskCase(client, caseId);
      } catch (error) {
        deps.alert('IDENTITY_LIVENESS_RISK_WRITE_FAILED', undefined, error instanceof Error ? error.message.split('|')[0].slice(0, 120) : undefined);
      }
    };
    const finishVerified = async (row: any, attemptsLeft: number) => {
      await promoteToNin(client, sub, row.legalFirstName, row.legalLastName, idType);
      return { status: 'VERIFIED', legalFirstName: row.legalFirstName, legalLastName: row.legalLastName, attemptsLeft };
    };
    if (saved?.status === 'VERIFIED') return finishVerified(saved, left);
    if (saved) {
      if (saved.failureReason === 'LIVENESS_FAILED') await recordLivenessRisk();
      const duplicate = isOwnDuplicate(saved)
        ? await otherAccountDetails(client, sub, saved, await identityOwner(client, sub, [saved.canonicalHash, saved.ninHash])) : {};
      return { status: saved.status, reason: saved.failureReason, attemptsLeft: left, ...registerName(saved), ...duplicate };
    }
    if (recent.some(r => r.status === 'MANUAL_REVIEW')) return { status: 'MANUAL_REVIEW', reason: 'ALREADY_IN_REVIEW', attemptsLeft: left };
    if (decision.action === 'LOCKED') fail('IDENTITY_LOCKED', 'Verification is locked after repeated failed attempts. Our team will review it and contact you.');
    if (decision.action === 'LOCK') {
      await lockIdentity(client, sub);
      fail('IDENTITY_LOCKED', 'Verification is locked after repeated failed attempts. Our team will review it and contact you.');
    }
    if (decision.action === 'REVIEW') {
      await openAttemptReview(client, sub);
      return { status: 'MANUAL_REVIEW', reason: 'ATTEMPT_LIMIT', attemptsLeft: 0 };
    }

    const base = { id, userId: sub, idType, ninHash, selfieKey: input.selfieKey, participants: [sub], createdAt: timestamp() };
    const record = async (status: 'VERIFIED' | 'FAILED' | 'MANUAL_REVIEW', extra: any) => {
      const r = await client.models.IdentityVerification.create({ ...base, ...extra, status });
      if (r.errors?.length || !r.data?.id) throw new Error('Identity verification could not be saved');
      const counted = countsAgainstUser({ failureReason: extra.failureReason });
      if (status === 'FAILED' && counted &&
          attemptDecision([...week, { createdAt: timestamp(), status, failureReason: extra.failureReason }], lockRow).action === 'LOCK') {
        await lockIdentity(client, sub);
      }
      return { status, reason: extra.failureReason, attemptsLeft: status === 'MANUAL_REVIEW' || !counted ? left : left - 1 };
    };
    const ownerElsewhere = (value: string) =>
      identityOwner(client, sub, [hmac(value, deps.pepper), deps.previousPepper ? hmac(value, deps.previousPepper) : null]);
    // An ID another account is verified with is not refused here. Saying so before the selfie is checked would tell
    // anyone who types a number that it is on Cleer; only its holder, shown by the face match below, is told.
    const claimedBy = await ownerElsewhere(presented);
    // Dojah confirmed today that the register has no such NIN: the same number is not paid for again.
    if (idType === 'NIN' && recent.some(r => r.ninHash === ninHash && r.failureReason === 'NIN_NOT_FOUND' && r.registerChecked === true)) {
      return { status: 'FAILED', reason: 'NIN_NOT_FOUND', attemptsLeft: left };
    }
    let provider: IdentityProvider;
    let evidence;
    try {
      provider = await deps.provider();
      evidence = idType === 'BVN' ? await provider.verifyBvnWithSelfie(identifier, selfie)
        : await provider.verifyNinWithSelfie(identifier, selfie);
    } catch (error) {
      identityProviderFailure(error, deps.alert);
    }
    const providerFields = { provider: provider.name, providerRef: evidence.ref,
      faceMatchScore: evidence.faceMatchScore, livenessScore: evidence.livenessScore, livenessPassed: evidence.livenessPassed };
    if (evidence.captureRejection) {
      const result = await record('FAILED', { ...providerFields, failureReason: evidence.captureRejection });
      if (evidence.captureRejection === 'LIVENESS_FAILED') {
        deps.alert('IDENTITY_LIVENESS_REJECTED');
        await recordLivenessRisk();
      }
      return result;
    }
    if (!evidence.found) {
      deps.alert('IDENTITY_NOT_FOUND', 404, evidence.providerNote);
      if (idType !== 'NIN' || !provider.lookupNin) return record('FAILED', { ...providerFields, failureReason: `${idType}_NOT_FOUND` });
      // The selfie check has said "not found" for NINs the register holds (11 Dec 2026). A plain lookup settles it.
      let register;
      try {
        register = await provider.lookupNin(identifier);
      } catch (error) {
        identityProviderFailure(error, deps.alert);
      }
      if (!register.found) return record('FAILED', { ...providerFields, failureReason: 'NIN_NOT_FOUND', registerChecked: true });
      deps.alert('IDENTITY_FACE_CHECK_UNAVAILABLE', 404, evidence.providerNote);
      if (!register.firstName?.trim() || !register.lastName?.trim()) identityProviderFailure(new DojahError(502, 'lookup_incomplete'), deps.alert);
      // The number is real; only the automatic selfie comparison failed. A reviewer compares the selfie with the record.
      const key = personKey(register.firstName, register.lastName, register.dob);
      const personHash = key ? hmac(key, deps.pepper) : undefined;
      const variantKey = personVariantKey(register.firstName, register.lastName, register.dob);
      const personVariantHash = variantKey ? hmac(variantKey, deps.pepper) : undefined;
      const ids = [personHash && personClaimId(personHash), personVariantHash && personVariantClaimId(personVariantHash)].filter(Boolean) as string[];
      const matches = await Promise.all(ids.map(id => get(client, 'IdentityClaim', id)));
      const samePerson = matches.find(other => other && other.userId !== sub);
      let registerPhotoKey: string | undefined;
      if (register.photo && deps.savePhoto) {
        const photoKey = `kyc/${user.identityId}/register-${id.slice(3, 23)}.jpg`;
        try {
          await deps.savePhoto(photoKey, Buffer.from(register.photo, 'base64'));
          registerPhotoKey = photoKey;
        } catch {
          deps.alert('IDENTITY_REGISTER_PHOTO_SAVE_FAILED');
        }
      }
      const profile = `${latest?.firstName ?? ''} ${latest?.lastName ?? ''}`;
      const review = await record('MANUAL_REVIEW', { ...providerFields, failureReason: 'FACE_CHECK_UNAVAILABLE',
        adultVerified: ageRejection(register.dob) === null, canonicalHash: hmac(identifier, deps.pepper),
        legalFirstName: titleCase(register.firstName), legalLastName: titleCase(register.lastName),
        nameMatchScore: nameMatchScore(profile, `${register.firstName} ${register.middleName ?? ''} ${register.lastName}`),
        ...(personHash ? { personHash } : {}), ...(personVariantHash ? { personVariantHash } : {}),
        ...(samePerson && samePerson.userId !== sub ? { possibleDuplicateOf: samePerson.userId } : {}),
        ...(registerPhotoKey ? { registerPhotoKey } : {}) });
      return review;
    }
    const rejection = identityEvidenceRejection(evidence);
    if (rejection === 'PROVIDER_INCOMPLETE') identityProviderFailure(new DojahError(502, 'provider_incomplete'), deps.alert);
    if (rejection) return record('FAILED', { ...providerFields, failureReason: rejection });

    const face = evidence.faceMatchScore ?? 0;
    if (face < 0.8 || (evidence.faceMatch === false && face >= FACE_PASS)) {
      return record('FAILED', { ...providerFields, failureReason: 'FACE_MISMATCH' });
    }
    const canonical = canonicalNin(idType, identifier, evidence);
    const owner = claimedBy ?? (canonical !== presented ? await ownerElsewhere(canonical) : null);
    // The selfie clearly matches the ID, so this is its holder: they already have an account, and may be told which.
    // A weaker match carries on as any other attempt would, to a review that never mentions the other account.
    if (owner && face >= FACE_PASS) {
      const fields = { ...providerFields, canonicalHash: hmac(canonical, deps.pepper), failureReason: claimedBy ? `${idType}_IN_USE` : 'IDENTITY_IN_USE' };
      const refused = await record('FAILED', fields);
      return { ...refused, ...await otherAccountDetails(client, sub, { ...fields, status: 'FAILED' }, owner) };
    }
    const first = evidence.firstName!, last = evidence.lastName!;
    const profileName = `${latest?.firstName ?? ''} ${latest?.lastName ?? ''}`;
    // With no name given yet (sign-up's "Pending Verification"), there is nothing to compare: the ID's name becomes the
    // account's name. The face, liveness and duplicate checks below still decide.
    const noNameYet = hasNoNameYet(latest);
    const key = personKey(first, last, evidence.dob);
    const personHash = key ? hmac(key, deps.pepper) : undefined;
    const variantKey = personVariantKey(first, last, evidence.dob);
    const personVariantHash = variantKey ? hmac(variantKey, deps.pepper) : undefined;
    const personIds = [personHash && personClaimId(personHash), personVariantHash && personVariantClaimId(personVariantHash)].filter(Boolean) as string[];
    const common = { ...providerFields, adultVerified: true, canonicalHash: hmac(canonical, deps.pepper),
      ...(personHash ? { personHash } : {}), ...(personVariantHash ? { personVariantHash } : {}),
      legalFirstName: titleCase(first), legalLastName: titleCase(last),
      ...(noNameYet ? {} : { nameMatchScore: nameMatchScore(profileName, `${first} ${evidence.middleName ?? ''} ${last}`) }) };
    const matches = await Promise.all(personIds.map(id => get(client, 'IdentityClaim', id)));
    const duplicate = matches.find(other => other && other.userId !== sub);
    const match = noNameYet || identityNamesMatch(profileName, first, last);
    if (!match || face < FACE_PASS) {
      const failureReason = !match ? 'NAME_MISMATCH' : 'FACE_MATCH_REVIEW';
      const review = await record('MANUAL_REVIEW', { ...common, failureReason, ...(duplicate ? { possibleDuplicateOf: duplicate.userId } : {}) });
      return { ...review, ...registerName({ ...common, status: 'MANUAL_REVIEW', failureReason }) };
    }
    // The same name and date of birth is already verified on another account, most likely through the other ID (a
    // NIN there, a BVN here, or the reverse). A reviewer decides; the customer is not told about the other account.
    if (duplicate) {
      deps.alert('IDENTITY_POSSIBLE_DUPLICATE');
      return record('MANUAL_REVIEW', { ...common, failureReason: 'POSSIBLE_DUPLICATE', possibleDuplicateOf: duplicate.userId });
    }
    const claims = [common.canonicalHash, ...personIds];
    if (!await commitVerifiedIdentity(client, claims, { ...base, ...common })) {
      const canonicalOwner = await identityOwner(client, sub, [common.canonicalHash]);
      if (canonicalOwner) {
        const fields = { ...common, failureReason: `${idType}_IN_USE` };
        const refused = await record('FAILED', fields);
        return { ...refused, ...await otherAccountDetails(client, sub, { ...fields, status: 'FAILED' }, canonicalOwner) };
      }
      const current = await Promise.all(personIds.map(id => get(client, 'IdentityClaim', id)));
      const competing = current.find(other => other && other.userId !== sub);
      if (!competing || competing.userId === sub) fail('TRY_AGAIN', 'The identity check changed while we saved it. Please try again.');
      deps.alert('IDENTITY_PERSON_CLAIM_RACE');
      return record('MANUAL_REVIEW', { ...common, failureReason: 'POSSIBLE_DUPLICATE', possibleDuplicateOf: competing.userId });
    }
    return finishVerified(common, left - 1);
  } finally {
    try {
      if (!await changeLease(client, sub, { expiresAt: timestamp() }, { token: { eq: token } })) deps.alert('IDENTITY_LEASE_RELEASE_FAILED');
    } catch {
      deps.alert('IDENTITY_LEASE_RELEASE_FAILED');
    }
  }
}
