import { getBaseUrl, tokenFromProcessEnv } from './flutterwave.client';

/** F5 · Nigerian bank list. Live from Flutterwave (cached 24h in the Lambda container), static fallback. */
export type Bank = { code: string; name: string; type: string };

let cache: { at: number; banks: Bank[] } | null = null;

export async function nigerianBanks(): Promise<Bank[]> {
  if (cache && Date.now() - cache.at < 86_400_000) return cache.banks;
  try {
    const res = await fetch(`${getBaseUrl(process.env.AMPLIFY_DATA_BUSINESS_ENV!)}/banks?country=NG`, { headers: { Authorization: `Bearer ${await tokenFromProcessEnv()}` } });
    const json: any = await res.json();
    const list: Bank[] = (json?.data ?? []).map((b: any) => ({ code: String(b.code), name: String(b.name).trim(), type: typeOf(String(b.name)) }))
      .filter((b: Bank) => b.code && b.name)
      .sort((a: Bank, b: Bank) => a.name.localeCompare(b.name));
    if (list.length > 20) { cache = { at: Date.now(), banks: list }; return list; }
  } catch { /* fall through */ }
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
const FALLBACK: Bank[] = [
  ['044', 'Access Bank'], ['023', 'Citibank Nigeria'], ['050', 'Ecobank Nigeria'], ['070', 'Fidelity Bank'], ['011', 'First Bank of Nigeria'],
  ['214', 'First City Monument Bank (FCMB)'], ['00103', 'Globus Bank'], ['058', 'Guaranty Trust Bank (GTBank)'], ['301', 'Jaiz Bank'], ['082', 'Keystone Bank'],
  ['303', 'Lotus Bank'], ['50515', 'Moniepoint Microfinance Bank'], ['999992', 'OPay'], ['999991', 'PalmPay'], ['50211', 'Kuda Microfinance Bank'],
  ['104', 'Parallex Bank'], ['076', 'Polaris Bank'], ['105', 'PremiumTrust Bank'], ['101', 'Providus Bank'], ['221', 'Stanbic IBTC Bank'],
  ['068', 'Standard Chartered Bank'], ['232', 'Sterling Bank'], ['100', 'SunTrust Bank'], ['302', 'TAJBank'], ['102', 'Titan Trust Bank'],
  ['032', 'Union Bank of Nigeria'], ['033', 'United Bank for Africa (UBA)'], ['215', 'Unity Bank'], ['035', 'Wema Bank'], ['057', 'Zenith Bank'],
  ['566', 'VFD Microfinance Bank'], ['51318', 'FairMoney Microfinance Bank'], ['565', 'Carbon Microfinance Bank'], ['120001', '9 Payment Service Bank'],
  ['120003', 'MoMo Payment Service Bank'], ['120002', 'HopePSBank'], ['120004', 'SmartCash Payment Service Bank'], ['50549', 'LAPO Microfinance Bank'],
].map(([code, name]) => ({ code, name, type: typeOf(name) })).sort((a, b) => a.name.localeCompare(b.name));

/** A bank's name from its code using the built-in list only (no network), for short notices. Empty when unknown. */
export function knownBankName(code: unknown): string {
  return FALLBACK.find(b => b.code === String(code ?? ''))?.name ?? '';
}
