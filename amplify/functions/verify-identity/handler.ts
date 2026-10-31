import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { S3Client, GetObjectCommand } from '@aws-sdk/client-s3';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/verify-identity';
import type { Schema } from '../../data/resource';
import { caller, fail } from '../shared/auth.utils';
import { hmac } from '../shared/limits';
import { nameMatchScore, NAME_MATCH_AUTO, NAME_MATCH_REVIEW } from '../shared/name-match';
import { getIdentityProvider } from '../shared/providers/identity-provider';
import { promoteToNin } from '../shared/kyc.utils';

const logger = new Logger({ serviceName: 'verify-identity' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const s3 = new S3Client({});

const MAX_ATTEMPTS_24H = 3;
const FACE_MIN = 0.8, LIVENESS_MIN = 0.8;

/**
 * NIN + selfie. On success the legal name from NIMC becomes the account name and is locked;
 * kycTier → NIN (limit ₦1m lifetime). The raw NIN is never stored — only last4 + HMAC for dedupe.
 */
export const handler: Schema['verifyIdentity']['functionHandler'] = async (event) => {
  const { sub } = caller(event);
  // v6: customer chooses NIN (NIMC) or BVN (NIBSS). Arg stays `nin` for backwards compatibility; `idType` defaults to NIN.
  const idType = ((event.arguments as any).idType === 'BVN' ? 'BVN' : 'NIN') as 'NIN' | 'BVN';
  const nin = event.arguments.nin.replace(/\D/g, '');
  const { selfieKey } = event.arguments;
  if (!/^\d{11}$/.test(nin)) fail(idType === 'BVN' ? 'INVALID_BVN' : 'INVALID_NIN', `${idType} must be 11 digits.`);

  const { data: user } = await client.models.User.get({ id: sub });
  if (!user) fail('USER_NOT_FOUND');
  if (user.kycTier === 'NIN' || user.kycTier === 'BUSINESS') return { status: 'VERIFIED', legalFirstName: user.legalFirstName, legalLastName: user.legalLastName, attemptsLeft: 0 };
  if (!selfieKey.startsWith(`kyc/${user.identityId}/`)) fail('INVALID_SELFIE_KEY');

  // Rate limit
  const since = new Date(Date.now() - 86_400_000).toISOString();
  const { data: recent } = await client.models.IdentityVerification.identityVerificationsByUser({ userId: sub, createdAt: { ge: since } });
  const attemptsUsed = recent.filter(r => r.status !== 'MANUAL_REVIEW').length;
  if (attemptsUsed >= MAX_ATTEMPTS_24H) fail('TOO_MANY_ATTEMPTS', 'Too many attempts. Try again in 24 hours or contact support.');
  if (recent.some(r => r.status === 'MANUAL_REVIEW')) return { status: 'MANUAL_REVIEW', reason: 'ALREADY_IN_REVIEW', attemptsLeft: MAX_ATTEMPTS_24H - attemptsUsed };

  // Separate hash namespaces so a NIN and a BVN can never collide; both enforce one person = one account.
  const ninHash = hmac(idType === 'BVN' ? `BVN:${nin}` : nin, env.NIN_PEPPER);
  const base = { userId: sub, idType, ninLast4: nin.slice(-4), ninHash, selfieKey, participants: [sub], createdAt: new Date().toISOString() };
  const record = async (status: 'VERIFIED' | 'FAILED' | 'MANUAL_REVIEW', extra: Record<string, any> = {}) =>
    client.models.IdentityVerification.create({ ...base, status, ...extra });

  // One NIN ↔ one account
  // During a pepper rotation, set NIN_PEPPER_PREVIOUS so identities verified under the old pepper still count.
  const previousPepper = process.env.NIN_PEPPER_PREVIOUS;
  const hashes = previousPepper ? [ninHash, hmac(idType === 'BVN' ? `BVN:${nin}` : nin, previousPepper)] : [ninHash];
  const dupes = (await Promise.all(hashes.map((h) => client.models.IdentityVerification.identityVerificationsByNinHash({ ninHash: h })))).flatMap((r) => r.data);
  if (dupes.some(d => d.userId !== sub && d.status === 'VERIFIED')) {
    await record('FAILED', { failureReason: idType === 'BVN' ? 'BVN_IN_USE' : 'NIN_IN_USE' });
    await client.models.ExceptionCase.create({ kind: 'DUPLICATE_ACCOUNT', severity: 'HIGH', status: 'OPEN', userId: sub, summary: `NIN ending ${nin.slice(-4)} already verified on another account`, suggestedAction: 'Compare devices + bank accounts; freeze the newer account if same person', createdAt: new Date().toISOString() });
    return { status: 'FAILED', reason: idType === 'BVN' ? 'BVN_IN_USE' : 'NIN_IN_USE', attemptsLeft: MAX_ATTEMPTS_24H - attemptsUsed - 1 };
  }

  const obj = await s3.send(new GetObjectCommand({ Bucket: process.env.VAULT_BUCKET!, Key: selfieKey }));
  const selfie = Buffer.from(await obj.Body!.transformToByteArray());

  const provider = getIdentityProvider();
  let r;
  try { r = idType === 'BVN' ? await provider.verifyBvnWithSelfie(nin, selfie) : await provider.verifyNinWithSelfie(nin, selfie); }
  catch (e: any) {
    logger.error('Provider error', { e: e.message });
    await record('FAILED', { failureReason: 'PROVIDER_ERROR', provider: provider.name });
    fail('PROVIDER_ERROR', `We couldn’t reach the ${idType === 'BVN' ? 'BVN' : 'NIN'} service. Please try again shortly.`);
  }
  const left = MAX_ATTEMPTS_24H - attemptsUsed - 1;
  if (!r.found) { const reason = idType === 'BVN' ? 'BVN_NOT_FOUND' : 'NIN_NOT_FOUND'; await record('FAILED', { failureReason: reason, provider: provider.name, providerRef: r.ref }); return { status: 'FAILED', reason, attemptsLeft: left }; }

  const legalFirst = titleCase(r.firstName!), legalLast = titleCase(r.lastName!);
  const nameScore = nameMatchScore(`${user.firstName} ${user.lastName}`, `${r.firstName} ${r.middleName ?? ''} ${r.lastName}`);
  const face = r.faceMatchScore ?? 0, live = r.livenessScore ?? 0;
  const common = { provider: provider.name, providerRef: r.ref, nameMatchScore: nameScore, livenessScore: live };

  if (live < LIVENESS_MIN) { await record('FAILED', { ...common, failureReason: 'LIVENESS_FAILED' }); return { status: 'FAILED', reason: 'LIVENESS_FAILED', attemptsLeft: left }; }
  if (face < FACE_MIN || nameScore < NAME_MATCH_REVIEW) {
    const reason = face < FACE_MIN ? 'FACE_MISMATCH' : 'NAME_MISMATCH';
    if (nameScore >= 0.4 && face >= 0.6) {   // borderline → humans decide
      await record('MANUAL_REVIEW', { ...common, failureReason: reason });
      await client.models.ExceptionCase.create({ kind: 'NAME_MISMATCH', severity: 'MEDIUM', status: 'OPEN', userId: sub, summary: `NIN check borderline (${reason}, name ${nameScore.toFixed(2)}, face ${face.toFixed(2)})`, suggestedAction: 'Compare selfie with NIMC photo; approve or reject in Verification', createdAt: new Date().toISOString() });
      return { status: 'MANUAL_REVIEW', reason, attemptsLeft: left };
    }
    await record('FAILED', { ...common, failureReason: reason });
    return { status: 'FAILED', reason, attemptsLeft: left };
  }
  if (nameScore < NAME_MATCH_AUTO) {
    await record('MANUAL_REVIEW', { ...common, failureReason: 'NAME_MISMATCH' });
    return { status: 'MANUAL_REVIEW', reason: 'NAME_MISMATCH', attemptsLeft: left };
  }

  // The real one-identity check: create fails if this hash is already claimed, even by a request at the same moment.
  const claim = await client.models.IdentityClaim.create({ id: ninHash, userId: sub, createdAt: new Date().toISOString() });
  if (claim.errors?.length) {
    const { data: owner } = await client.models.IdentityClaim.get({ id: ninHash });
    if (!owner || owner.userId !== sub) {
      await record('FAILED', { ...common, failureReason: idType === 'BVN' ? 'BVN_IN_USE' : 'NIN_IN_USE' });
      return { status: 'FAILED', reason: idType === 'BVN' ? 'BVN_IN_USE' : 'NIN_IN_USE', attemptsLeft: left };
    }
  }
  await record('VERIFIED', common);
  await promoteToNin(client, sub, legalFirst, legalLast);
  await client.models.User.update({ id: sub, idType } as any);
  return { status: 'VERIFIED', legalFirstName: legalFirst, legalLastName: legalLast, attemptsLeft: left };
};

const titleCase = (s: string) => s.toLowerCase().replace(/\b\p{L}/gu, c => c.toUpperCase());
