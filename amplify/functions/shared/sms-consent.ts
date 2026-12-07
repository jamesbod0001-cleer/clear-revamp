import { createHash } from 'node:crypto';
export const SMS_CONSENT_VERSION = '2026-11-13';
/** Client declaration, not identity proof. Never log raw phones or arbitrary metadata. */
export function smsConsentEvidence(phone: string, pool: string, metadata: Record<string, string> | undefined, now = Date.now()) {
  if (metadata?.smsConsentVersion !== SMS_CONSENT_VERSION || metadata.smsConsentSource !== 'cleer-sms-request-dialog') throw new Error('SMS_CONSENT_REQUIRED');
  const at = Date.parse(metadata.smsConsentAt);
  if (!Number.isFinite(at) || now - at > 10 * 60_000 || at > now + 60_000) throw new Error('SMS_CONSENT_REQUIRED');
  return { consentVersion: SMS_CONSENT_VERSION, consentSource: 'cleer-sms-request-dialog', declaredAt: new Date(at).toISOString(), receivedAt: new Date(now).toISOString(), subjectHash: createHash('sha256').update(`${pool}:${phone}`).digest('hex') };
}
