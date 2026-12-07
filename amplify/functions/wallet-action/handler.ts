import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/wallet-action';
import type { Schema } from '../../data/resource';
import { caller, fail } from '../shared/auth.utils';
import { listAll } from '../shared/list-all';
import { balanceKobo, walletIsOpen } from '../shared/wallet-ledger';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

export const handler = async (event: any): Promise<string> => {
  const { sub } = caller(event);
  if (!walletIsOpen(process.env)) fail('WALLET_OFF', 'Wallet isn’t available yet.');
  const { data: me } = await client.models.User.get({ id: sub });
  if (!me || me.accountStatus === 'FROZEN' || me.accountStatus === 'CLOSED') fail('FORBIDDEN', 'Contact support about your account.');
  if (me!.kycTier === 'PHONE' || !me!.kycTier) fail('KYC_REQUIRED', 'Verify your identity to use Wallet.');

  switch (event.arguments.action) {
    case 'balance': {
      const lines = await listAll<any>((nextToken) => client.models.WalletLedgerLine.list({ filter: { accountId: { eq: `USER:${sub}` } }, nextToken }));
      return JSON.stringify({ balanceKobo: balanceKobo(lines) });
    }
    // Top-up and withdrawal need the licensed partner's adapter (WalletPartner in shared/wallet-ledger.ts).
    default:
      return fail('NOT_AVAILABLE', 'This isn’t available yet.');
  }
};
