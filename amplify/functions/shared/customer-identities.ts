import { CognitoIdentityProviderClient, ListUsersCommand, ListUsersInGroupCommand } from '@aws-sdk/client-cognito-identity-provider';
import type { IdentityDirectory } from './customer-journey';
const cognito = new CognitoIdentityProviderClient({});
/** Read only, current native registrations. Never requests credentials or authentication challenges. */
export async function customerIdentities(poolId = process.env.USER_POOL_ID, api = cognito): Promise<IdentityDirectory> {
  if (!poolId) throw new Error('Customer registration directory is not configured.');
  const users: any[] = [], staffIds: string[] = [];
  let token: string | undefined;
  do {
    const page = await api.send(new ListUsersCommand({ UserPoolId: poolId, Limit: 60, PaginationToken: token }));
    users.push(...page.Users ?? []); token = page.PaginationToken;
  } while (token);
  do {
    const page = await api.send(new ListUsersInGroupCommand({ UserPoolId: poolId, GroupName: 'ADMIN', Limit: 60, NextToken: token }));
    for (const user of page.Users ?? []) {
      const id = user.Attributes?.find(a => a.Name === 'sub')?.Value;
      if (id) staffIds.push(id);
    }
    token = page.NextToken;
  } while (token);
  return { users, staffIds };
}
