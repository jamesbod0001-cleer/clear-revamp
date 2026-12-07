/** Email ownership never establishes phone ownership. Accept Cognito's boolean/string claims only. */
export const verifiedClaim = (v: unknown) => v === true || v === 'true';
export function verifiedPhone(claims: Record<string, any> = {}): string | undefined {
  return verifiedClaim(claims.phone_number_verified) && /^\+[1-9]\d{7,14}$/.test(claims.phone_number ?? '') ? claims.phone_number : undefined;
}
/** Emails are kept lowercased and trimmed, whatever case the sign-in service holds. */
export const storedEmail = (v: unknown) => typeof v === 'string' && v.trim() ? v.trim().toLowerCase() : undefined;
export const discoverableByPhone = (user: { isPhoneVerified?: boolean | null } | null | undefined) => !!user && user.isPhoneVerified !== false;
/** Fields to rewrite so an existing profile matches Cognito's verified contact details. Empty when already in sync. */
export function contactRefresh(profile: Record<string, any>, claims: Record<string, any>) {
  const phone = String(claims.phone_number ?? '');
  const next: Record<string, any> = {
    isPhoneVerified: !!verifiedPhone(claims),
    email: storedEmail(claims.email) ?? null,
    isEmailVerified: verifiedClaim(claims.email_verified),
    ...(/^\+[1-9]\d{7,14}$/.test(phone) ? { phoneNumber: phone } : {}),
  };
  return Object.fromEntries(Object.entries(next).filter(([k, v]) => (profile[k] ?? null) !== v));
}
export function profileFromClaims(sub: string, claims: Record<string, any>, identityId: unknown) {
  const phone = String(claims.phone_number ?? '');
  if (!/^\+[1-9]\d{7,14}$/.test(phone) || !verifiedPhone(claims) && !verifiedClaim(claims.email_verified)) throw new Error('CONTACT_VERIFICATION_REQUIRED');
  if (typeof identityId !== 'string' || !/^[a-z]{2}-[a-z]+-\d:[a-f0-9-]{36}$/.test(identityId)) throw new Error('INVALID_IDENTITY');
  return { id: sub, identityId, phoneNumber: phone, isPhoneVerified: !!verifiedPhone(claims),
    firstName: String(claims.given_name || 'Pending'), lastName: String(claims.family_name || 'Verification'),
    email: storedEmail(claims.email), isEmailVerified: verifiedClaim(claims.email_verified), flutterwaveCustomerId: '' };
}
