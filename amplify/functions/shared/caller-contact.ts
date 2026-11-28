import { CognitoIdentityProviderClient, GetUserCommand } from '@aws-sdk/client-cognito-identity-provider';
import { verifiedClaim } from './contact-verification';

/** Flutter's default API provider sends an access token, which omits contact attributes. */
export async function callerContact(event: any, sub: string, cognito: { send(command: any): Promise<any> } = new CognitoIdentityProviderClient({})) {
  const claims = event.identity?.claims ?? {};
  const header = Object.entries(event.request?.headers ?? {}).find(([k]) => k.toLowerCase() === 'authorization')?.[1];
  if (typeof header === 'string' && header.length < 20_000) {
    try {
      const token = header.replace(/^Bearer\s+/i, '');
      const user = await cognito.send(new GetUserCommand({ AccessToken: token }));
      const attributes = Object.fromEntries((user.UserAttributes ?? []).map((a: any) => [a.Name, a.Value]));
      if (attributes.sub !== sub) throw new Error('CONTACT_IDENTITY_MISMATCH');
      return attributes;
    } catch (e: any) {
      if (e.message === 'CONTACT_IDENTITY_MISMATCH') throw e;
      // An explicitly configured ID-token API provider can use its AppSync-validated claims.
      if (claims.sub === sub && (verifiedClaim(claims.phone_number_verified) || verifiedClaim(claims.email_verified))) return claims;
      throw new Error('CONTACT_IDENTITY_UNAVAILABLE');
    }
  }
  if (claims.sub === sub && (verifiedClaim(claims.phone_number_verified) || verifiedClaim(claims.email_verified))) return claims;
  throw new Error('CONTACT_IDENTITY_UNAVAILABLE');
}
