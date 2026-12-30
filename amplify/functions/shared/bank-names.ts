/**
 * Nigerian banks by NIBSS/CBN code, built in (no network). The bank list falls back to these when Flutterwave can't be
 * reached (banks.ts); kept apart so a function that only needs a name for a notice doesn't load the payment client.
 */
export const KNOWN_BANKS: ReadonlyArray<readonly [string, string]> = [
  ['044', 'Access Bank'], ['023', 'Citibank Nigeria'], ['050', 'Ecobank Nigeria'], ['070', 'Fidelity Bank'], ['011', 'First Bank of Nigeria'],
  ['214', 'First City Monument Bank (FCMB)'], ['00103', 'Globus Bank'], ['058', 'Guaranty Trust Bank (GTBank)'], ['301', 'Jaiz Bank'], ['082', 'Keystone Bank'],
  ['303', 'Lotus Bank'], ['50515', 'Moniepoint Microfinance Bank'], ['999992', 'OPay'], ['999991', 'PalmPay'], ['50211', 'Kuda Microfinance Bank'],
  ['104', 'Parallex Bank'], ['076', 'Polaris Bank'], ['105', 'PremiumTrust Bank'], ['101', 'Providus Bank'], ['221', 'Stanbic IBTC Bank'],
  ['068', 'Standard Chartered Bank'], ['232', 'Sterling Bank'], ['100', 'SunTrust Bank'], ['302', 'TAJBank'], ['102', 'Titan Trust Bank'],
  ['032', 'Union Bank of Nigeria'], ['033', 'United Bank for Africa (UBA)'], ['215', 'Unity Bank'], ['035', 'Wema Bank'], ['057', 'Zenith Bank'],
  ['566', 'VFD Microfinance Bank'], ['51318', 'FairMoney Microfinance Bank'], ['565', 'Carbon Microfinance Bank'], ['120001', '9 Payment Service Bank'],
  ['120003', 'MoMo Payment Service Bank'], ['120002', 'HopePSBank'], ['120004', 'SmartCash Payment Service Bank'], ['50549', 'LAPO Microfinance Bank'],
];

/** A bank's name from its code using the built-in list only (no network), for short notices. Empty when unknown. */
export function knownBankName(code: unknown): string {
  return KNOWN_BANKS.find(([c]) => c === String(code ?? ''))?.[1] ?? '';
}
