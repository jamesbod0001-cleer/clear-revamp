import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { canonicalEmail, isThrowawayEmail } from './contact-claims';

export interface EmailSignupPayload {
  username: string; email: string; phone: string; privatePassword: string; bootstrapPassword: string; accessToken?: string;
}
export interface EmailSignupSession {
  id: string; revision: number; state: 'CREATING' | 'PENDING' | 'VERIFYING' | 'SENDING' | 'COMPLETE';
  cipher: string; expiresAt: number; attempts: number; lastSentAt: number; leaseUntil: number;
}
export interface EmailSignupDeps {
  now(): number;
  get(id: string): Promise<EmailSignupSession | undefined>;
  create(row: EmailSignupSession): Promise<void>;
  save(before: EmailSignupSession, patch: Partial<EmailSignupSession>): Promise<EmailSignupSession>;
  reserve(keys: { key: string; limit: number; seconds: number }[]): Promise<void>;
  seal(payload: EmailSignupPayload, id: string): Promise<string>;
  open(cipher: string, id: string): Promise<EmailSignupPayload>;
  provision(payload: EmailSignupPayload): Promise<string>;
  sendCode(accessToken: string): Promise<void>;
  verifyEmail(accessToken: string, email: string, code: string): Promise<void>;
  handoff(username: string, password: string): Promise<void>;
  /** True when this email (in any Gmail/+tag spelling) or this phone is already on a live account. */
  contactTaken?(email: string, phone: string): Promise<boolean>;
}
export const signupHash = (s: string) => createHash('sha256').update(s).digest('hex');
function fail(code: string): never { throw new Error(code); }
const mask = (email: string) => `${email.slice(0, 1)}***@${email.split('@')[1]}`;
const password = () => `Aa!${randomBytes(30).toString('base64url')}`;
const complete = (p: EmailSignupPayload) => ({ complete: true, username: p.username, password: p.bootstrapPassword });

/** Native EMAIL verification. No SMS challenge is rerouted and no phone-verified flag is set. */
export async function emailSignup(d: EmailSignupDeps, action: string, input: any, ip: string) {
  if (!input || typeof input.handle !== 'string' || !/^[a-f0-9]{64}$/.test(input.handle)) fail('SIGNUP_SESSION_EXPIRED');
  const id = `EMAIL#${signupHash(input.handle)}`, now = d.now();
  await d.reserve([{ key: `request-ip:${signupHash(ip)}`, limit: 30, seconds: 600 }, { key: 'request-global', limit: 120, seconds: 60 }]);
  let row = await d.get(id);
  if (action === 'start') {
    const email = String(input.email ?? '').trim().toLowerCase(), phone = String(input.phone ?? '');
    if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || !/^\+[1-9]\d{7,14}$/.test(phone)) fail('SIGNUP_CONTACT_INVALID');
    if (isThrowawayEmail(email)) fail('SIGNUP_EMAIL_THROWAWAY');
    if (!row && d.contactTaken && await d.contactTaken(email, phone)) fail('SIGNUP_CONTACT_REGISTERED');
    if (!row) {
      const p: EmailSignupPayload = { username: `email-${randomUUID()}`, email, phone, privatePassword: password(), bootstrapPassword: password() };
      row = { id, revision: 0, state: 'CREATING', cipher: await d.seal(p, id), expiresAt: Math.floor(now / 1000) + 600, attempts: 0, lastSentAt: 0, leaseUntil: now + 45_000 };
      await d.create(row);
    } else {
      if (row.expiresAt * 1000 <= now) fail('SIGNUP_SESSION_EXPIRED');
      const p = await d.open(row.cipher, id);
      if (p.email !== email || p.phone !== phone) fail('SIGNUP_CONTACT_CHANGED');
      if (row.state === 'COMPLETE') return complete(p);
      if (row.state === 'PENDING') return { complete: false, destination: mask(p.email), deliveryMedium: 'EMAIL' };
      if (row.leaseUntil > now) fail('SIGNUP_REQUEST_IN_PROGRESS');
      if ((row.state === 'VERIFYING' || row.state === 'SENDING') && p.accessToken) {
        // A timed-out confirmation/resend must not reprovision the identity or invalidate its code.
        await d.save(row, { state: 'PENDING', leaseUntil: 0 });
        return { complete: false, destination: mask(p.email), deliveryMedium: 'EMAIL' };
      }
      row = await d.save(row, { state: 'CREATING', leaseUntil: now + 45_000 });
    }
    const p = await d.open(row.cipher, id);
    await deliveryBudget(d, p, ip);
    const accessToken = await d.provision(p);
    const payload = { ...p, accessToken };
    // Store the server-only token before sending, so a failed response can be retried safely.
    row = await d.save(row, { cipher: await d.seal(payload, id) });
    await d.sendCode(accessToken);
    await d.save(row, { state: 'PENDING', leaseUntil: 0, lastSentAt: now });
    return { complete: false, destination: mask(p.email), deliveryMedium: 'EMAIL' };
  }
  if (!row || row.expiresAt * 1000 <= now) fail('SIGNUP_SESSION_EXPIRED');
  const p = await d.open(row.cipher, id);
  if (!p.username.startsWith('email-') || !p.accessToken) fail('SIGNUP_SESSION_EXPIRED');
  if (row.state === 'COMPLETE') return complete(p);
  if (row.state !== 'PENDING' && row.leaseUntil > now) fail('SIGNUP_REQUEST_IN_PROGRESS');
  if (action === 'resend') {
    if (row.attempts >= 5) fail('SIGNUP_ATTEMPTS_EXCEEDED');
    if (now - row.lastSentAt < 45_000) fail('SIGNUP_RESEND_COOLDOWN');
    await deliveryBudget(d, p, ip);
    row = await d.save(row, { state: 'SENDING', leaseUntil: now + 45_000 });
    try {
      await d.sendCode(p.accessToken);
      await d.save(row, { state: 'PENDING', lastSentAt: now, leaseUntil: 0 });
    } catch (e) {
      await d.save(row, { state: 'PENDING', leaseUntil: 0 });
      throw e;
    }
    return { complete: false, destination: mask(p.email), deliveryMedium: 'EMAIL' };
  }
  if (action !== 'confirm') fail('SIGNUP_ACTION_INVALID');
  if (typeof input.code !== 'string' || !/^\d{6}$/.test(input.code)) fail('CodeMismatchException');
  if (row.attempts >= 5) fail('SIGNUP_ATTEMPTS_EXCEEDED');
  row = await d.save(row, { state: 'VERIFYING', attempts: row.attempts + 1, leaseUntil: now + 45_000 });
  try {
    await d.verifyEmail(p.accessToken, p.email, input.code);
    await d.handoff(p.username, p.bootstrapPassword);
    await d.save(row, { state: 'COMPLETE', leaseUntil: 0 });
    return complete(p);
  } catch (e) {
    await d.save(row, { state: 'PENDING', leaseUntil: 0 });
    throw e;
  }
}
export function emailDailyCap(source: Record<string, string | undefined> = process.env) {
  const n = Number(source.EMAIL_SIGNUP_DAILY_CAP);
  return Number.isInteger(n) && n > 0 ? n : 40;
}
/**
 * The caller's address as AppSync passes it on: X-Forwarded-For reads "<anything the client sent>, <the caller as AWS's
 * edge saw it>, <that edge server>". The last entry is AWS's own edge server, which changes from request to request, so
 * keying limits on it let every request through (penetration test F1, 22 Dec 2026: 72 lookups an hour against a
 * limit of 30). The one before it was added by AWS too and is the caller. Entries before that can be forged.
 * The firewall's per-address rules (backend.ts) are the main limit; this keeps the code's own limits meaningful.
 */
export function callerIp(header: unknown) {
  const hops = String(header ?? '').split(',').map(s => s.trim()).filter(Boolean);
  return (hops.at(-2) ?? hops.at(-1) ?? 'unknown').slice(0, 64);
}
async function deliveryBudget(d: EmailSignupDeps, p: EmailSignupPayload, ip: string) {
  await d.reserve([
    // One network address cannot use up the shared daily allowance below. reserve() is all-or-nothing, so a refused
    // address takes nothing from the shared counters.
    { key: `delivery-ip-hour:${signupHash(ip)}`, limit: 4, seconds: 3600 },
    { key: `delivery-ip-day:${signupHash(ip)}`, limit: 8, seconds: 86400 },
    // Counted on the canonical address, so Gmail dots and +tags share one allowance.
    { key: `email:${signupHash(canonicalEmail(p.email) ?? p.email)}`, limit: 5, seconds: 3600 },
    { key: `phone:${signupHash(p.phone)}`, limit: 5, seconds: 3600 },
    { key: 'delivery-global-minute', limit: 10, seconds: 60 },
    // Cognito's default email sender allows ~50/day; raise EMAIL_SIGNUP_DAILY_CAP only after configuring SES.
    { key: 'delivery-global-day', limit: emailDailyCap(), seconds: 86400 },
  ]);
}
