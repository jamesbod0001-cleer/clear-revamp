import { listAll } from '../shared/list-all';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { CognitoIdentityProviderClient, ListUsersCommand, AdminUserGlobalSignOutCommand, AdminDisableUserCommand } from '@aws-sdk/client-cognito-identity-provider';
import { env } from '$amplify/env/account-action';
import type { Schema } from '../../data/resource';
import { caller, fail } from '../shared/auth.utils';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const cognito = new CognitoIdentityProviderClient({});
const OPEN = ['AWAITING_RECIPIENT', 'AWAITING_FUNDING', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'DISPUTED'];

/**
 * accountAction(action, payload) — self-service from the exit survey.
 *   survey      {reason}                 → ExitSurvey row
 *   claimOffer  {reason}                 → EXIT_OFFER promo (next fee waived, 30 days), once per account
 *   pause       {reason}                 → accountStatus PAUSED (no marketing; log in to resume)
 *   resume      {}                       → ACTIVE
 *   close       {reason}                 → blocked while any agreement is open; CLOSED + signed out + disabled
 */
export const handler: Schema['accountAction']['functionHandler'] = async (event) => {
  const { sub } = caller(event);
  const p = typeof event.arguments.payload === 'string' ? JSON.parse(event.arguments.payload) : (event.arguments.payload ?? {});
  const reason = ['FEES', 'SLOW', 'DISPUTE', 'RARELY_USE', 'OTHER'].includes(p.reason) ? p.reason : 'OTHER';
  const now = new Date().toISOString();
  const survey = (outcome: 'CLAIMED_OFFER' | 'PAUSED' | 'CONTACTED_SUPPORT' | 'CLOSED') => client.models.ExitSurvey.create({ userId: sub, reason, outcome, createdAt: now });

  switch (event.arguments.action) {
    case 'claimOffer': {
      const { data: promos } = await client.models.Promo.promosByUser({ userId: sub });
      if (promos.some(x => x.kind === 'EXIT_OFFER')) fail('ALREADY_CLAIMED', 'You’ve already used this offer.');
      await client.models.Promo.create({ userId: sub, kind: 'EXIT_OFFER', label: 'Your next transaction is fee-free', maxAmount: 1_000_000, usesLeft: 1, expiresAt: new Date(Date.now() + 30 * 86_400_000).toISOString(), participants: [sub] });
      await survey('CLAIMED_OFFER');
      return JSON.stringify({ ok: true, message: 'Offer applied — your next transaction is fee-free (30 days).' });
    }
    case 'pause': {
      const { data: current } = await client.models.User.get({ id: sub });
      if (current?.accountStatus === 'FROZEN' || current?.accountStatus === 'CLOSED') fail('NOT_ALLOWED', 'Contact support about your account.');
      await client.models.User.update({ id: sub, accountStatus: 'PAUSED' });
      await survey('PAUSED');
      return JSON.stringify({ ok: true, message: 'Account paused. Log in any time to resume.' });
    }
    case 'resume': {
      // Only undoes the user's own pause: a staff freeze or a closed account stays as it is.
      const { data: me } = await client.models.User.get({ id: sub });
      if (me?.accountStatus !== 'PAUSED') fail('NOT_PAUSED', 'Your account isn’t paused. Contact support if you need help.');
      await client.models.User.update({ id: sub, accountStatus: 'ACTIVE' });
      return JSON.stringify({ ok: true, message: 'Welcome back.' });
    }
    case 'contactSupport':
      await survey('CONTACTED_SUPPORT');
      return JSON.stringify({ ok: true });
    case 'close': {
      const [sent, received, closing] = await Promise.all([
        listAll<any>((nextToken) => client.models.Agreement.list({ filter: { senderId: { eq: sub } }, limit: 1000, nextToken })),
        listAll<any>((nextToken) => client.models.Agreement.list({ filter: { recipientId: { eq: sub } }, limit: 1000, nextToken })),
        client.models.User.get({ id: sub }),
      ]);
      if ((closing.data?.referralBalance ?? 0) > 0) fail('BALANCE_REMAINING', 'Withdraw your referral balance first.');
      const open = [...sent, ...received].filter(a => OPEN.includes(a.status!));
      if (open.length) fail('OPEN_AGREEMENTS', `Finish or cancel your ${open.length} open agreement${open.length === 1 ? '' : 's'} first.`);
      await client.models.User.update({ id: sub, accountStatus: 'CLOSED' });
      await survey('CLOSED');
      const r = await cognito.send(new ListUsersCommand({ UserPoolId: process.env.USER_POOL_ID!, Filter: `sub = "${sub}"`, Limit: 1 }));
      const username = r.Users?.[0]?.Username;
      if (username) {
        await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: process.env.USER_POOL_ID!, Username: username }));
        await cognito.send(new AdminDisableUserCommand({ UserPoolId: process.env.USER_POOL_ID!, Username: username }));
      }
      return JSON.stringify({ ok: true, message: 'Your account is closed. Your records are kept as required by law.' });
    }
    default: fail('UNKNOWN_ACTION');
  }
};
