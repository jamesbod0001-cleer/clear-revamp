// Provider-neutral wallet ledger: double-entry and append-only. The partner bank stays the source of truth.

export interface LedgerLine { accountId: string; direction: 'DEBIT' | 'CREDIT'; amountKobo: number }

/** Every posting must balance, in whole kobo, so rounding can never create money. */
export function postingError(lines: LedgerLine[]): string | null {
  if (lines.length < 2) return 'NEEDS_TWO_LINES';
  if (lines.some((l) => !Number.isInteger(l.amountKobo) || l.amountKobo <= 0)) return 'INVALID_AMOUNT';
  const net = lines.reduce((sum, l) => sum + (l.direction === 'CREDIT' ? l.amountKobo : -l.amountKobo), 0);
  return net === 0 ? null : 'UNBALANCED';
}

/** Customer balance: credits less debits. */
export const balanceKobo = (lines: Array<Pick<LedgerLine, 'direction' | 'amountKobo'>>) =>
  lines.reduce((sum, l) => sum + (l.direction === 'CREDIT' ? l.amountKobo : -l.amountKobo), 0);

/** Posts once: line ids come from the posting id, and create fails if a line already exists. */
export async function post(client: any, postingId: string, lines: LedgerLine[], memo: string): Promise<void> {
  const error = postingError(lines);
  if (error) throw new Error(error);
  const createdAt = new Date().toISOString();
  for (const [index, line] of lines.entries()) {
    const { errors } = await client.models.WalletLedgerLine.create({ id: `${postingId}:${index}`, postingId, memo, createdAt, ...line });
    if (errors?.length) throw new Error('POSTING_ALREADY_EXISTS');
  }
}

/** Requires the build switch and a named licensed partner. Both must be set deliberately. */
export const walletIsOpen = (source: Record<string, string | undefined>) => source.WALLET_ENABLED === 'true' && !!source.WALLET_PARTNER;

/** What the licensed partner's adapter must provide. There is deliberately no implementation yet. */
export interface WalletPartner {
  createVirtualAccount(userId: string): Promise<{ accountNumber: string; bankName: string }>;
  balanceKobo(userId: string): Promise<number>;
  withdraw(userId: string, amountKobo: number, destination: { accountNumber: string; bankCode: string }, reference: string): Promise<{ status: 'PENDING' | 'SUCCESSFUL' | 'FAILED' }>;
}
