/** A CustomSMSSender code proves phone ownership; never deliver it to email instead. */
export function requireSmsDestination(phone: string, source: Record<string, string | undefined> = process.env) {
  if (!/^\+[1-9]\d{7,14}$/.test(phone)) throw new Error('SMS_DESTINATION_INVALID');
  if (phone.startsWith('+1') && source.NANP_SMS_READY !== 'true') throw new Error('SMS_DESTINATION_NOT_READY: US and Canada phone verification is awaiting SMS sender activation.');
}
export function signupOtpCapabilities(source: Record<string, string | undefined> = process.env) {
  return { signupOtpChannel: source.EMAIL_SIGNUP_ENABLED === 'true' ? 'EMAIL' : 'SMS', emailSignupEnabled: source.EMAIL_SIGNUP_ENABLED === 'true', nanpSmsReady: source.NANP_SMS_READY === 'true', whatsappOtpEnabled: source.WHATSAPP_OTP_ENABLED === 'true',
    voiceOtpEnabled: source.VOICE_OTP_ENABLED === 'true',
    // Start fresh on a number another account signs in with, and recover an account by ID (number-recovery.ts).
    numberRecoveryEnabled: source.NUMBER_RECOVERY_ENABLED === 'true',
    // The account lock after a bank change from a brand-new phone (takeover-lock.ts).
    takeoverLockEnabled: source.TAKEOVER_LOCK_ENABLED === 'true' };
}
