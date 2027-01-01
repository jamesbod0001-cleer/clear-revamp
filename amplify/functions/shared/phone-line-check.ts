import { parsePhoneNumberFromString, type NumberType } from 'libphonenumber-js/max';
import { GetCommand, PutCommand } from '@aws-sdk/lib-dynamodb';

/**
 * Only a mobile number on a SIM card gets a code that proves a number: at sign-up, on a resend, and when a number is
 * added or changed. Each code is a paid text, and numbers from "virtual number" websites (internet/VoIP lines with no
 * SIM) let one person open account after account. Owner decision, 1 Jan 2027.
 *
 * Two checks, in this order:
 *  1. phoneLineRefusal: Google's phone number rules (libphonenumber-js, the full "max" metadata). Free, offline, every
 *     number. It knows each country's number ranges: a valid number, and whether its range is mobile, landline, VoIP,
 *     toll-free and so on. US and Canada numbers can't be told apart this way (FIXED_LINE_OR_MOBILE): they pass here,
 *     and are also held back by NANP_SMS_READY (otp-routing.ts).
 *  2. lookupLineRefusal: Termii's live number check (Status API), which asks the network what the line really is. Off
 *     until TERMII_LOOKUP_ENABLED=true: Termii has to switch the service on for the account, and its answer for a
 *     virtual number has to be seen once first. When it can't answer, the code is sent (the first check and the text
 *     limits in otp-send-limits.ts still apply) and LINE_LOOKUP_FAILED is logged, which backend.ts alarms on.
 */
export type LineRefusal = 'NUMBER_INVALID' | 'NUMBER_NOT_MOBILE';

/** The words a refused person sees, by code. The app shows its own translated sentence for each code. */
export const LINE_REFUSAL_TEXT: Record<LineRefusal, string> = {
  NUMBER_INVALID: 'This isn’t a valid phone number. Check it and try again.',
  NUMBER_NOT_MOBILE: 'Use a mobile number on a SIM card. Internet, virtual and landline numbers can’t receive Cleer codes.',
};

/** Ranges a SIM-card mobile can be in. FIXED_LINE_OR_MOBILE is how US and Canada numbers read (see above). */
const MOBILE_TYPES = new Set<NumberType>(['MOBILE', 'FIXED_LINE_OR_MOBILE']);

/** Why `phone` (E.164, "+234…") may not get a code, or null when it may. [log] hears of a valid number of no known type. */
export function phoneLineRefusal(phone: string, log: (msg: string, info: Record<string, unknown>) => void = console.info): LineRefusal | null {
  const parsed = /^\+[1-9]\d{6,14}$/.test(phone ?? '') ? parsePhoneNumberFromString(phone) : undefined;
  if (!parsed || !parsed.isValid()) return 'NUMBER_INVALID';
  const type = parsed.getType();
  // A valid number whose range the rules give no type: let it through rather than turn a real person away.
  if (!type) { log('LINE_TYPE_UNKNOWN', { country: parsed.country ?? '', number: `•••${phone.slice(-4)}` }); return null; }
  return MOBILE_TYPES.has(type) ? null : 'NUMBER_NOT_MOBILE';
}

/** Throws "NUMBER_…: words" for a number that may not get a code, the form the app reads refusals in. */
export function refuseNonMobile(phone: string): void {
  const refusal = phoneLineRefusal(phone);
  if (!refusal) return;
  // Counted in the logs (how many landline/VoIP/invalid numbers are turned away); the last four digits only.
  console.warn('LINE_REFUSED', { refusal, country: parsePhoneNumberFromString(phone ?? '')?.country ?? '', number: `•••${String(phone ?? '').slice(-4)}` });
  throw new Error(`${refusal}: ${LINE_REFUSAL_TEXT[refusal]}`);
}

// ---- Termii live check --------------------------------------------------------------------------------------------

/** An answer is kept this long, so resends and a second try don't pay for another check. */
export const LINE_LOOKUP_CACHE_DAYS = 30;
/** Cognito gives the code sender a few seconds; the check must leave time to send the text. */
export const LINE_LOOKUP_TIMEOUT_MS = 2_500;

type Store = { send(command: any): Promise<any> };
export type LookupDeps = {
  source?: Record<string, string | undefined>;
  request?: typeof fetch;
  store?: Store;
  table?: string;
  log?: (msg: string, info: Record<string, unknown>) => void;
  now?: number;
};

export const lineLookupOn = (source: Record<string, string | undefined> = process.env) => source.TERMII_LOOKUP_ENABLED === 'true';

/**
 * Termii's answer for `phone`: NUMBER_NOT_MOBILE when the network says the line isn't a mobile; null when it is a
 * mobile, when the check is off, or when Termii couldn't answer (or answered in a way not yet seen).
 */
export async function lookupLineRefusal(phone: string, deps: LookupDeps = {}): Promise<LineRefusal | null> {
  const source = deps.source ?? process.env;
  if (!lineLookupOn(source)) return null;
  const log = deps.log ?? ((msg, info) => console.warn(msg, info));
  const last4 = `•••${phone.slice(-4)}`;
  const key = `line#${phone}`;
  const now = deps.now ?? Date.now();
  if (deps.store && deps.table) {
    try {
      const cached = (await deps.store.send(new GetCommand({ TableName: deps.table, Key: { id: key } })))?.Item;
      if (cached && (cached.expiresAt ?? 0) * 1000 > now) return (cached.refusal as LineRefusal | undefined) ?? null;
    } catch { /* no cache: ask Termii */ }
  }
  let refusal: LineRefusal | null;
  try {
    refusal = await askTermii(phone, source, deps.request ?? fetch);
  } catch (e: any) {
    log('LINE_LOOKUP_FAILED', { number: last4, reason: String(e?.name === 'TimeoutError' ? 'timeout' : e?.message ?? e).slice(0, 60) });
    return null;
  }
  if (deps.store && deps.table) {
    try {
      await deps.store.send(new PutCommand({ TableName: deps.table, Item: {
        id: key, refusal: refusal ?? undefined, expiresAt: Math.floor(now / 1000) + LINE_LOOKUP_CACHE_DAYS * 86_400,
      } }));
    } catch { /* the answer still stands; the next request asks again */ }
  }
  if (refusal) log('LINE_LOOKUP_REFUSED', { number: last4, refusal });
  return refusal;
}

async function askTermii(phone: string, source: Record<string, string | undefined>, request: typeof fetch): Promise<LineRefusal | null> {
  let base: URL;
  try { base = new URL(source.TERMII_SMS_BASE_URL ?? ''); } catch { throw new Error('TERMII_LOOKUP_NOT_READY'); }
  // The key travels in the address, so it only ever goes to a termii.com host (as termii-sms.ts).
  if (base.protocol !== 'https:' || !/^(?:[a-z0-9-]+\.)*termii\.com$/.test(base.hostname) || base.port ||
      base.username || base.password || base.search || base.hash || !/^\/?$/.test(base.pathname)) throw new Error('TERMII_LOOKUP_NOT_READY');
  const key = source.TERMII_API_KEY?.trim();
  if (!key || /\s/.test(key)) throw new Error('TERMII_LOOKUP_NOT_READY');
  const country = parsePhoneNumberFromString(phone)?.country;
  if (!country) throw new Error('TERMII_LOOKUP_NO_COUNTRY');
  const url = new URL('/api/insight/number/query', base.origin);
  url.search = new URLSearchParams({ api_key: key, phone_number: phone.slice(1), country_code: country }).toString();
  const response = await request(url.href, { method: 'GET', redirect: 'error', signal: AbortSignal.timeout(LINE_LOOKUP_TIMEOUT_MS) });
  if (!response.ok) throw new Error(`TERMII_LOOKUP_${response.status}`);
  const body: any = await response.json().catch(() => null);
  const result = Array.isArray(body?.result) ? body.result[0] : undefined;
  if (body?.status !== true || !result) throw new Error('TERMII_LOOKUP_UNREADABLE');
  // Termii doesn't document how it reports a number that isn't real; its per-number status is 200 when found. Any other
  // status is treated as "couldn't check" (the code is sent, LINE_LOOKUP_FAILED logged) until a real answer has been
  // seen, so an answer nobody has read yet can never turn a real person away.
  if (result.status != null && Number(result.status) !== 200) throw new Error(`TERMII_LOOKUP_STATUS_${Number(result.status)}`);
  const lineType = String(result.operatorDetail?.lineType ?? '').trim();
  if (!lineType) throw new Error('TERMII_LOOKUP_NO_LINE_TYPE');
  return /^mobile$/i.test(lineType) ? null : 'NUMBER_NOT_MOBILE';
}
