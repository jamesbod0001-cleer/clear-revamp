import { Logger } from '@aws-lambda-powertools/logger';
import { withinRateLimit } from './rate-limit';

const logger = new Logger({ serviceName: 'otp-send-limits' });

type Allow = (name: string, subject: string, limit: number, windowSec: number) => Promise<boolean>;
const cap = (v: string | undefined, fallback: number) => { const n = Number(v); return Number.isInteger(n) && n > 0 ? n : fallback; };

/**
 * Sign-up, resend and password reset can be called by anyone, and each one sends a paid message.
 * One number gets a few codes; numbers outside Nigeria share a small daily allowance (where message-pumping
 * fraud is aimed); everything together has a daily ceiling. The number is checked first so a refused number
 * takes nothing from the shared allowances.
 *
 * Password reset codes have an allowance of their own. Anyone who knows a number can ask for a reset without
 * signing in, so if resets counted against the number's other codes, a stranger could use them all up and keep the
 * owner from signing in or confirming their number for the rest of the day. Reset codes come in short windows (a
 * few every 15 minutes), so a burst of requests only blocks resets briefly, with a daily cap per number that keeps
 * the cost of a flood small.
 */
export async function requireOtpAllowance(phone: string, source: Record<string, string | undefined> = process.env,
  allow: Allow = (name, subject, limit, windowSec) => withinRateLimit(name, subject, limit, windowSec, undefined, source.OTP_LIMIT_TABLE),
  trigger?: string) {
  const reset = trigger === 'CustomSMSSender_ForgotPassword';
  const refuse = (bucket: string): never => {
    // Anyone can ask for a reset without signing in. A spike in refused ones is someone flooding one or many numbers
    // (backend.ts alarms on it). Only the last four digits are logged.
    if (reset) logger.warn('PASSWORD_RESET_REFUSED', { bucket, number: `•••${phone.slice(-4)}`, abroad: !phone.startsWith('+234') });
    throw new Error('OTP_LIMIT_REACHED: Too many codes requested. Try again later.');
  };
  if (reset) {
    if (!(await allow('otpResetQuarter', phone, 3, 900))) refuse('otpResetQuarter');
    if (!(await allow('otpResetDay', phone, 12, 86400))) refuse('otpResetDay');
  } else {
    if (!(await allow('otpPhoneHour', phone, 5, 3600))) refuse('otpPhoneHour');
    if (!(await allow('otpPhoneDay', phone, 10, 86400))) refuse('otpPhoneDay');
  }
  if (!phone.startsWith('+234') && !(await allow('otpAbroadDay', 'all', cap(source.OTP_ABROAD_DAILY_CAP, 200), 86400))) refuse('otpAbroadDay');
  if (!(await allow('otpDay', 'all', cap(source.OTP_DAILY_CAP, 2000), 86400))) refuse('otpDay');
}
