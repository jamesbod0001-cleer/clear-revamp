import { fail } from './auth.utils';
import { listAll } from './list-all';
import { payoutNameVerdict } from './payout-name';
import { openDealsOnAccount } from './payout-hold';
import { holdForNewBank } from './new-bank-hold';
import { createActivityRecord } from './activity.utils';

/**
 * A bank account is saved once, by its number and bank. Anyone could save someone else's number first and so stop its
 * real owner adding it. Payouts were never at risk (they go only to an account in the payee's verified name), but the
 * owner was shut out. This gives the account to the caller when:
 *   - the caller's ID is verified and the bank's name for the account is the caller's (checked before this is called),
 *   - the bank's name is not the holder's, nor a name staff accepted for the holder (a closed holder keeps nothing),
 *   - no deal of the holder's still pays into it and no payout to it is on its way.
 * The holder is told. Any other case keeps the account where it is.
 *
 * `held` is the saved row; `row` is what the caller would save; `bankName` is the name the check used.
 */
export async function reclaimPayoutAccount(client: any, caller: any, held: any, row: { accountNumber: string; bankCode: string; bankName: string; accountName: string; currency: string; userId: string }, bankName: string) {
  const taken = () => fail('BANK_ACCOUNT_ALREADY_LINKED', 'This bank account is already linked to another Cleer account. Sign in with that account or contact support.');
  // Only a verified name can outrank the holder: a profile name can be typed to match anything.
  if (caller?.nameLocked !== true) taken();
  const holderId: string | null = held?.userId ?? null;
  const holder = holderId ? (await client.models.User.get({ id: holderId })).data : null;
  if (holder && holder.accountStatus !== 'CLOSED' && payoutNameVerdict(holder, bankName, held.nameAcceptedName).ok) taken();

  const busy = () => fail('BANK_ACCOUNT_BUSY', 'Another Cleer account still has money being paid into this bank account. Try again once that is done, or contact support.');
  if (holderId && (await openDealsOnAccount(client, holderId, row.accountNumber, row.bankCode)).count > 0) busy();
  const pending = await listAll<any>(nextToken => client.models.Payout.payoutsByStatus({ status: 'PENDING' },
    { filter: { recipientAccountNumber: { eq: row.accountNumber }, recipientBankCode: { eq: row.bankCode } }, nextToken }));
  if (pending.some(p => p.recipientAccountNumber === row.accountNumber && p.recipientBankCode === row.bankCode)) busy();

  // New to the caller, so its first payout waits like any new bank. Saved first: a hold that fails hands nothing over.
  await holdForNewBank(client, caller.id);
  const unchanged = holderId ? { userId: { eq: holderId } } : { or: [{ userId: { attributeExists: false } }, { userId: { attributeType: '_null' } }] };
  const moved: any = await client.graphql({
    query: `mutation ReclaimPayoutAccount($input: UpdatePayoutDestinationInput!, $condition: ModelPayoutDestinationConditionInput) {
      updatePayoutDestination(input: $input, condition: $condition) { accountNumber bankCode } }`,
    // What the bank and staff said about the holder's use of it does not carry over to the caller.
    variables: { input: { ...row, bankResolvedName: null, nameAcceptedName: null, nameAcceptedBy: null, nameAcceptedAt: null }, condition: unchanged },
  });
  if (moved?.errors?.length) fail('TRY_AGAIN', 'We couldn’t add this account just now. Try again.');

  if (holderId) {
    // The holder's main bank choice no longer points at an account they don't have.
    const main = (await client.models.MainPayout.get({ id: holderId }).catch(() => ({ data: null }))).data;
    if (main && main.accountNumber === row.accountNumber && main.bankCode === row.bankCode) await client.models.MainPayout.delete({ id: holderId }).catch(() => undefined);
    await createActivityRecord(client, holderId, 'PAYMENT', 'A bank account was removed',
      `${row.bankName} ••${row.accountNumber.slice(-4)} was removed from your Cleer account because the bank says it belongs to someone else. Add a bank account in your own name to get paid.`).catch(() => undefined);
  }
  return row;
}
