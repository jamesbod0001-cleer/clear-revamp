import { withinRateLimit } from './rate-limit';

type Allow = (name: string, subject: string, limit: number, windowSec: number) => Promise<boolean>;
const cap = (v: string | undefined, fallback: number) => { const n = Number(v); return Number.isInteger(n) && n > 0 ? n : fallback; };

/**
 * Sign-up, resend and password reset can be called by anyone, and each one sends a paid message.
 * One number gets a few codes; numbers outside Nigeria share a small daily allowance (where message-pumping
 * fraud is aimed); everything together has a daily ceiling. The number is checked first so a refused number
 * takes nothing from the shared allowances.
 */
export async function requireOtpAllowance(phone: string, source: Record<string, string | undefined> = process.env,
  allow: Allow = (name, subject, limit, windowSec) => withinRateLimit(name, subject, limit, windowSec, undefined, source.OTP_LIMIT_TABLE)) {
  const refuse = (): never => { throw new Error('OTP_LIMIT_REACHED: Too many codes requested. Try again later.'); };
  if (!(await allow('otpPhoneHour', phone, 5, 3600))) refuse();
  if (!(await allow('otpPhoneDay', phone, 10, 86400))) refuse();
  if (!phone.startsWith('+234') && !(await allow('otpAbroadDay', 'all', cap(source.OTP_ABROAD_DAILY_CAP, 200), 86400))) refuse();
  if (!(await allow('otpDay', 'all', cap(source.OTP_DAILY_CAP, 2000), 86400))) refuse();
}
