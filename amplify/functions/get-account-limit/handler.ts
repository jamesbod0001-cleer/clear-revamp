import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/get-account-limit';
import type { Schema } from '../../data/resource';
import { caller, fail } from '../shared/auth.utils';
import { describeLimit, withDayUse } from '../shared/limits';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

/** App calls this before create/join/fund to show "₦x remaining" and route to NIN when needed. */
export const handler: Schema['getAccountLimit']['functionHandler'] = async (event) => {
  const { sub } = caller(event);
  const { data: user } = await client.models.User.get({ id: sub });
  if (!user) fail('USER_NOT_FOUND');
  const d = describeLimit(await withDayUse(client, user));
  return { tier: d.tier, limit: d.limit, used: d.used, remaining: d.remaining, nextTier: d.nextTier, nextLimit: d.nextLimit };
};
