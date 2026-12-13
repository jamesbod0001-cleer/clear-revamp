import { createHash } from 'node:crypto';
import { RULES } from './rules';
import { recentReports, parseSubject } from './scam-shield';

/**
 * Who may pay without an account. Nigeria is treated as high risk (owner, 9 Dec 2026), so every check here fails
 * closed: when a check can't be made, no code is sent and the buyer is asked to make an account instead.
 *
 * 1. The number's country is one guest pay is open to (RULES.guestPay.countries).
 * 2. No scam report against the number, and no restricted (frozen, suspended, closed) Cleer account on it.
 * 3. The SIM behind the number hasn't changed within RULES.guestPay.simSwapHours: a recent SIM swap is the usual way
 *    a thief receives someone else's codes. Checked with a SIM-swap provider set by SIM_SWAP_URL and SIM_SWAP_KEY.
 */
const G = RULES.guestPay;
const fail = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };
const ACCOUNT_FIRST = 'For your safety, pay with a Cleer account for this one. It takes a minute.';

export type SimSwapAnswer = { swapped: boolean } | { unknown: true };
export type SimSwapCheck = (phone: string, maxAgeHours: number) => Promise<SimSwapAnswer>;

/**
 * A SIM-swap provider over HTTP, in the CAMARA "check" shape that telcos and aggregators share
 * (POST { phoneNumber, maxAge } → { swapped }). SIM_SWAP_URL is the provider's check address and SIM_SWAP_KEY its key.
 * Anything other than a clear yes or no (no provider set, an error, a timeout, a number it doesn't cover) is
 * "unknown", and unknown refuses the code.
 */
export function httpSimSwap(url = process.env.SIM_SWAP_URL, key = process.env.SIM_SWAP_KEY, fetcher: typeof fetch = fetch): SimSwapCheck {
  return async (phone, maxAgeHours) => {
    if (!url || !key) return { unknown: true };
    try {
      const res = await fetcher(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${key}` },
        body: JSON.stringify({ phoneNumber: phone, maxAge: maxAgeHours }),
        signal: AbortSignal.timeout(8_000),
      });
      if (!res.ok) return { unknown: true };
      const body: any = await res.json().catch(() => null);
      const swapped = body?.swapped ?? body?.entity?.swapped ?? body?.data?.swapped;
      return typeof swapped === 'boolean' ? { swapped } : { unknown: true };
    } catch {
      return { unknown: true };
    }
  };
}

export const countryAllowed = (phone: string, countries: readonly string[] = G.countries) => countries.some(c => phone.startsWith(c));

/** Throws a plain reason when this number may not pay as a guest; returns when it may. */
export async function assertGuestNumberSafe(client: any, phone: string, opts: { simSwap?: SimSwapCheck; now?: number } = {}) {
  const now = opts.now ?? Date.now();
  if (!countryAllowed(phone)) fail('GUEST_NOT_HERE', `Paying without an account is only open to Nigerian numbers for now. ${ACCOUNT_FIRST}`);
  const subject = parseSubject(phone);
  if (!subject) fail('GUEST_REFUSED', ACCOUNT_FIRST);
  const [reports, users] = await Promise.all([
    recentReports(client, subject!.key, now),
    client.models.User.userByPhone({ phoneNumber: phone }).then((r: any) => r?.data ?? []),
  ]).catch(() => fail('GUEST_REFUSED', ACCOUNT_FIRST));
  if (reports.count >= G.reportsBlockAt) fail('GUEST_REFUSED', ACCOUNT_FIRST);
  if (users.some((u: any) => ['FROZEN', 'SUSPENDED', 'CLOSED'].includes(u.accountStatus ?? ''))) fail('GUEST_REFUSED', ACCOUNT_FIRST);
  const swap = await (opts.simSwap ?? httpSimSwap())(phone, G.simSwapHours);
  if (!('swapped' in swap) || swap.swapped) fail('GUEST_REFUSED', ACCOUNT_FIRST);
}

/** A number as a short fingerprint, for counting guest payments without keeping the number in the key. */
export const guestKey = (phone: string) => createHash('sha256').update(`guest:${phone}`).digest('hex').slice(0, 32);
