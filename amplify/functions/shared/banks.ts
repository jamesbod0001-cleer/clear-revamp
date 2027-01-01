import { getBaseUrl, tokenFromProcessEnv } from './flutterwave.client';
import { KNOWN_BANKS } from './bank-names';

export { knownBankName } from './bank-names';

/** F5 · Nigerian bank list. Live from Flutterwave (cached 24h in the Lambda container), static fallback. */
export type Bank = { code: string; name: string; type: string };

let cache: { at: number; banks: Bank[] } | null = null;

export async function nigerianBanks(): Promise<Bank[]> {
  if (cache && Date.now() - cache.at < 86_400_000) return cache.banks;
  try {
    const res = await fetch(`${getBaseUrl(process.env.AMPLIFY_DATA_BUSINESS_ENV!)}/banks?country=NG`, { headers: { Authorization: `Bearer ${await tokenFromProcessEnv()}` }, signal: AbortSignal.timeout(5_000) });
    const json: any = await res.json();
    const list: Bank[] = (json?.data ?? []).map((b: any) => ({ code: String(b.code), name: String(b.name).trim(), type: typeOf(String(b.name)) }))
      .filter((b: Bank) => b.code && b.name)
      .sort((a: Bank, b: Bank) => a.name.localeCompare(b.name));
    if (list.length > 20) { cache = { at: Date.now(), banks: list }; return list; }
  } catch { /* no answer in 5 s, or an error: the static list below */ }
  return FALLBACK;
}

const typeOf = (n: string) =>
  /payment service|psb/i.test(n) ? 'Payment service bank'
  : /microfinance|mfb/i.test(n) ? 'Microfinance'
  : /merchant/i.test(n) ? 'Merchant'
  : /jaiz|taj|lotus|non-interest/i.test(n) ? 'Non-interest'
  : /opay|palmpay|kuda|moniepoint|paga|carbon|fairmoney|vfd/i.test(n) ? 'Digital'
  : 'Commercial';

/** Used only if the Flutterwave call fails. Codes are NIBSS/CBN codes; verify before go-live. */
const FALLBACK: Bank[] = KNOWN_BANKS.map(([code, name]) => ({ code, name, type: typeOf(name) })).sort((a, b) => a.name.localeCompare(b.name));
