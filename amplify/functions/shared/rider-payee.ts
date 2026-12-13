import { createHmac } from 'node:crypto';
import { fail } from './auth.utils';
import { canonicalNin, claimIdentity, identityEvidenceRejection } from './identity-policy';
import { nameMatchScore, NAME_MATCH_AUTO } from './name-match';
import { setRiderFeeBank, externalRiderId, BANK_OPEN, needsRiderBank } from './rider-payments';
import { listAll } from './list-all';
import { RULES } from './rules';

export interface RiderVerificationDeps {
  /** Keeps the selfie as verification evidence. The rider page posts it inline; it has no storage credentials. */
  storeSelfie(key: string, jpeg: Buffer): Promise<void>;
  verify(idType: 'NIN'|'BVN', id: string, selfie: Buffer): Promise<any>;
  bankName(number: string, bankCode: string): Promise<string>;
  pepper: string;
}
const changed = (client: any, input: any, condition: any) => client.graphql({ query: `mutation RiderVerificationAttempt($input: UpdateRiderAccessInput!, $condition: ModelRiderAccessConditionInput) { updateRiderAccess(input: $input, condition: $condition) { id } }`, variables: { input, condition } });
/** Bearer scope was checked by riderWebAction. Bank details never come from the requester. */
export async function riderPayeeAction(client: any, link: any, s: any, input: any, deps: RiderVerificationDeps) {
  if (!s.riderFeeAgreementId) fail('NO_RIDER_PAYMENT');
  const fee = (await client.models.Agreement.get({ id: s.riderFeeAgreementId })).data;
  // The bank can be added once, any time until the fee is paid out: usually after delivery, when the page asks for it.
  if (!fee || fee.recipientId !== s.riderUserId || fee.deliveryShipmentId !== s.id || !BANK_OPEN.includes(fee.status) || !needsRiderBank(fee)) fail('PAYEE_LOCKED');
  const key = `riders/${link.id}/selfie-${Date.now()}.jpg`;
  if (!fee.acceptedAt && input.acceptFee !== true) fail('FEE_ACCEPTANCE_REQUIRED');
  const accountNumber = String(input.accountNumber ?? ''), bankCode = String(input.bankCode ?? '');
  if (!/^\d{10}$/.test(accountNumber) || !/^\d{3,8}$/.test(bankCode)) fail('INVALID_BANK');
  let user = (await client.models.User.get({ id: s.riderUserId })).data;
  if (user && ['FROZEN','CLOSED'].includes(user.accountStatus)) fail('ACCOUNT_RESTRICTED');
  // Registered riders use their existing identity; an external rider verifies on this page without a Cleer app install.
  if (!user || !['NIN','BUSINESS'].includes(user.kycTier)) {
    if (s.riderUserId !== externalRiderId(link.phone)) fail('RIDER_VERIFICATION_REQUIRED');
    if (!deps.pepper || deps.pepper.length < 16) fail('IDENTITY_UNAVAILABLE');
    const idType = input.idType === 'BVN' ? 'BVN' : 'NIN', identifier = String(input.identifier ?? '');
    if (!/^\d{11}$/.test(identifier)) fail('INVALID_ID', 'Enter your 11-digit NIN or BVN.');
    const selfie = riderSelfie(input.selfie);
    const since = new Date(Date.now()-86400000).toISOString();
    const recent = await listAll<any>(nextToken => client.models.IdentityVerification.identityVerificationsByUser({ userId: s.riderUserId, createdAt: { ge: since } }, { nextToken }));
    if (recent.length >= 3 || (link.verificationAttempts ?? 0) >= 3) fail('TOO_MANY_ATTEMPTS');
    const claim = await changed(client, { id: link.id, verificationAttempts: (link.verificationAttempts ?? 0)+1 }, {
      verificationAttempts: link.verificationAttempts == null ? { attributeExists: false } : { eq: link.verificationAttempts },
    });
    if (claim.errors?.length || !claim.data?.updateRiderAccess) fail('TRY_AGAIN');
    const hash = createHmac('sha256', deps.pepper).update(idType === 'BVN' ? `BVN:${identifier}` : identifier).digest('hex');
    const evidence = { userId: s.riderUserId, ninHash: hash, ninLast4: identifier.slice(-4), idType, selfieKey: key, participants: [s.riderUserId], createdAt: new Date().toISOString() };
    const audit = async (status: string, extra: any) => {
      const r = await client.models.IdentityVerification.create({ ...evidence, status, ...extra });
      if (r.errors?.length || !r.data) fail('VERIFICATION_SAVE_FAILED');
    };
    let result: any;
    try { await deps.storeSelfie(key, selfie); result = await deps.verify(idType, identifier, selfie); }
    catch { await audit('FAILED', { failureReason: 'PROVIDER_ERROR' }); fail('IDENTITY_UNAVAILABLE', 'Identity verification is unavailable. Your fee has not been accepted.'); }
    const rejection = result.captureRejection ?? (!result.found ? 'NOT_FOUND' :
      identityEvidenceRejection(result) ?? (result.faceMatch === false || (result.faceMatchScore ?? 0) < .9 ? 'FACE_MISMATCH' : null));
    if (rejection) { await audit('FAILED', { failureReason: rejection }); fail('VERIFICATION_FAILED', 'Identity verification was not successful.'); }
    // A BVN is keyed by itself when its record carries no NIN (Dojah's never do), as for customers.
    const nin = canonicalNin(idType, identifier, result);
    const canonicalHash = createHmac('sha256', deps.pepper).update(nin).digest('hex');
    const historical = await listAll<any>(nextToken => client.models.IdentityVerification.identityVerificationsByNinHash({ ninHash: canonicalHash }, { nextToken }));
    if (historical.some(r => r.userId !== s.riderUserId && r.status === 'VERIFIED') || !await claimIdentity(client, canonicalHash, s.riderUserId)) fail('IDENTITY_IN_USE', 'This identity already has a Cleer profile. Ask the requester to select that profile.');
    const profile = { id: s.riderUserId, identityId: `external-rider:${s.riderUserId}`, accountType: 'EXTERNAL_RIDER', phoneNumber: link.phone,
      firstName: result.firstName, lastName: result.lastName, legalFirstName: result.firstName, legalLastName: result.lastName,
      isPhoneVerified: false, kycTier: 'NIN', nameLocked: true, accountStatus: 'ACTIVE', ninVerifiedAt: new Date().toISOString(),
      flutterwaveCustomerId: '', notificationPreferences: JSON.stringify({push:false,email:false,sms:false}), lifetimeVolume: user?.lifetimeVolume ?? 0 };
    await audit('VERIFIED', { canonicalHash, legalFirstName: result.firstName, legalLastName: result.lastName, adultVerified: true, providerRef: result.ref, faceMatchScore: result.faceMatchScore, livenessScore: result.livenessScore });
    const saved = user ? await client.models.User.update(profile) : await client.models.User.create(profile);
    if (saved.errors?.length || !saved.data) fail('VERIFICATION_SAVE_FAILED');
    user = saved.data;
  }
  // Name comes from the identity provider, not an entered rider name or an image.
  let accountName: string;
  try { accountName = await deps.bankName(accountNumber, bankCode); } catch { fail('BANK_UNAVAILABLE', 'Bank verification is unavailable. Try again later.'); }
  if (nameMatchScore(`${user.legalFirstName ?? user.firstName} ${user.legalLastName ?? user.lastName}`, accountName!) < NAME_MATCH_AUTO) fail('BANK_NAME_MISMATCH');
  const old = await client.models.PayoutDestination.get({ accountNumber, bankCode });
  if (old.errors?.length) fail('BANK_UNAVAILABLE');
  if (old.data && old.data.userId !== user.id) fail('BANK_ALREADY_LINKED');
  if (!old.data || !user.firstPayoutHoldUntil) {
    // Claim the cooling period before creating a spendable destination. A failed hold write must leave no bank record.
    const held = await client.models.User.update({ id:user.id, firstPayoutHoldUntil: new Date(Date.now()+RULES.payouts.newBankHoldMs).toISOString() });
    if (held.errors?.length || !held.data) fail('BANK_SAVE_FAILED');
  }
  if (!old.data) {
    const created = await client.models.PayoutDestination.create({ accountNumber, bankCode, currency:'NGN', userId:user.id, bankName:bankCode, accountName:accountName! });
    if (created.errors?.length || !created.data) fail('BANK_SAVE_FAILED');
  }
  const after = await setRiderFeeBank(client, s, user.id, accountNumber, bankCode);
  return { ok:true, message: ['AWAITING_FUNDING'].includes(after.status) && !fee.acceptedAt ? 'Identity and bank verified. Fee accepted; waiting for the requester to pay.'
    : ['DELIVERED','CONFIRMED','RETURNED'].includes(s.status) ? 'Bank added. Your fee is sent to it after a short safety check.' : 'Bank added. Your fee is sent to it after the delivery.' };
}

/** Base64 JPEG from the rider page, already downscaled in the browser. */
export function riderSelfie(raw: unknown): Buffer {
  if (typeof raw !== 'string' || raw.length > 2_000_000 || !/^[A-Za-z0-9+/]+=*$/.test(raw)) fail('INVALID_SELFIE', 'Take a clear selfie and try again.');
  const bytes = Buffer.from(raw as string, 'base64');
  if (bytes.length < 1000 || bytes.length > 1_500_000 || bytes[0] !== 0xff || bytes[1] !== 0xd8) fail('INVALID_SELFIE', 'Take a clear selfie and try again.');
  return bytes;
}
