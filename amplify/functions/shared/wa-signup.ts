import { randomBytes, randomUUID } from 'node:crypto';
import {
  AdminCreateUserCommand, AdminDeleteUserCommand, AdminGetUserCommand, AdminSetUserPasswordCommand,
  GetUserAttributeVerificationCodeCommand, InitiateAuthCommand, VerifyUserAttributeCommand,
} from '@aws-sdk/client-cognito-identity-provider';

/**
 * Creating a Cleer account from WhatsApp, with the same proof as the app: Cognito texts a code to the number and the
 * customer types it back. Nothing here marks a phone or email verified administratively (as native-email-signup.ts).
 * The profile is then made by the app's own syncProfile (client-write), called with the new account's own token,
 * so every sign-up rule (one account per phone/email, closed-account checks) is the app's.
 */
type Send = { send(command: any): Promise<any> };
type Invoke = (payload: Record<string, any>) => Promise<any>;
export type WaSignupConfig = { pool: string; client: string; identityPool: string; region: string };
const attrs = (rows: { Name?: string; Value?: string }[] | undefined) => Object.fromEntries((rows ?? []).map(a => [a.Name!, a.Value!]));
const password = () => `Aa1!${randomBytes(30).toString('base64url')}`;
export const WA_USERNAME = /^wa-[a-f0-9-]{36}$/;
function deny(code: string): never { throw new Error(code); }

export function waSignup(cognito: Send, config: () => WaSignupConfig, syncProfile: Invoke, request: typeof fetch = fetch) {
  /** A fresh session for an account this flow created and that is still unverified. The password is never kept. */
  async function session(username: string, phone: string) {
    if (!WA_USERNAME.test(username)) deny('SIGNUP_SESSION_EXPIRED');
    const c = config();
    const a = attrs((await cognito.send(new AdminGetUserCommand({ UserPoolId: c.pool, Username: username }))).UserAttributes);
    if (a.phone_number !== phone) deny('SIGNUP_SESSION_EXPIRED');
    const secret = password();
    await cognito.send(new AdminSetUserPasswordCommand({ UserPoolId: c.pool, Username: username, Password: secret, Permanent: true }));
    const auth = await cognito.send(new InitiateAuthCommand({ ClientId: c.client, AuthFlow: 'USER_PASSWORD_AUTH', AuthParameters: { USERNAME: username, PASSWORD: secret } }));
    const r = auth.AuthenticationResult;
    if (!r?.AccessToken || !r?.IdToken) deny('SIGNUP_UNAVAILABLE');
    return { access: r.AccessToken as string, id: r.IdToken as string, verified: a.phone_number_verified === 'true', sub: a.sub as string };
  }

  return {
    /** Makes the Cognito account (phone unverified) and texts the code. Returns the username to keep in the chat session. */
    async start(input: { phone: string; firstName: string; lastName: string; email?: string }) {
      const c = config(), username = `wa-${randomUUID()}`;
      await cognito.send(new AdminCreateUserCommand({ UserPoolId: c.pool, Username: username, MessageAction: 'SUPPRESS', TemporaryPassword: password(),
        UserAttributes: [{ Name: 'phone_number', Value: input.phone }, { Name: 'phone_number_verified', Value: 'false' },
          { Name: 'given_name', Value: input.firstName }, { Name: 'family_name', Value: input.lastName }, { Name: 'custom:otp_channel', Value: 'SMS' },
          ...(input.email ? [{ Name: 'email', Value: input.email }, { Name: 'email_verified', Value: 'false' }] : [])] }));
      const s = await session(username, input.phone);
      await cognito.send(new GetUserAttributeVerificationCodeCommand({ AccessToken: s.access, AttributeName: 'phone_number' }));
      return username;
    },
    async resend(username: string, phone: string) {
      const s = await session(username, phone);
      if (s.verified) deny('SIGNUP_SESSION_EXPIRED');
      await cognito.send(new GetUserAttributeVerificationCodeCommand({ AccessToken: s.access, AttributeName: 'phone_number' }));
    },
    /** Checks the code, then creates the profile through syncProfile. Returns the new account's id. */
    async finish(username: string, phone: string, code: string) {
      const s = await session(username, phone);
      if (!s.verified) {
        try { await cognito.send(new VerifyUserAttributeCommand({ AccessToken: s.access, AttributeName: 'phone_number', Code: code })); }
        catch (e: any) {
          if (e?.name === 'CodeMismatchException') deny('SIGNUP_CODE_WRONG');
          if (e?.name === 'ExpiredCodeException') deny('SIGNUP_CODE_EXPIRED');
          if (e?.name === 'AliasExistsException') deny('SIGNUP_PHONE_IN_USE');
          throw e;
        }
      }
      const c = config();
      // The storage identity the app would get at sign-in, so uploads (selfie, photos) land in this account's own folder.
      const r = await request(`https://cognito-identity.${c.region}.amazonaws.com/`, { method: 'POST',
        headers: { 'content-type': 'application/x-amz-json-1.1', 'x-amz-target': 'AWSCognitoIdentityService.GetId' },
        body: JSON.stringify({ IdentityPoolId: c.identityPool, Logins: { [`cognito-idp.${c.region}.amazonaws.com/${c.pool}`]: s.id } }) });
      const identityId = r.ok ? (await r.json() as any)?.IdentityId : undefined;
      if (typeof identityId !== 'string') deny('SIGNUP_UNAVAILABLE');
      const profile = await syncProfile({ identity: { sub: s.sub, claims: { sub: s.sub }, groups: [] }, request: { headers: { authorization: s.access } },
        arguments: { action: 'syncProfile', input: JSON.stringify({ identityId }) }, info: { fieldName: 'clientWrite' }, source: 'whatsapp-assistant' });
      if (profile?.id !== s.sub) deny('SIGNUP_UNAVAILABLE');
      return s.sub;
    },
    /** Removes an account this flow started that never confirmed its number (cancelled or restarted). */
    async discard(username: string, phone: string) {
      if (!WA_USERNAME.test(username)) return;
      const c = config();
      try {
        const a = attrs((await cognito.send(new AdminGetUserCommand({ UserPoolId: c.pool, Username: username }))).UserAttributes);
        if (a.phone_number === phone && a.phone_number_verified !== 'true') await cognito.send(new AdminDeleteUserCommand({ UserPoolId: c.pool, Username: username }));
      } catch (e: any) { if (e?.name !== 'UserNotFoundException') throw e; }
    },
  };
}
export type WaSignup = ReturnType<typeof waSignup>;
