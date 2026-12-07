import { AdminCreateUserCommand, AdminGetUserCommand, AdminSetUserPasswordCommand, AdminDeleteUserCommand, InitiateAuthCommand, GetUserAttributeVerificationCodeCommand, VerifyUserAttributeCommand, GetUserCommand } from '@aws-sdk/client-cognito-identity-provider';
import type { EmailSignupPayload } from './email-signup';
const attrs = (rows: { Name?: string; Value?: string }[] | undefined) => Object.fromEntries((rows ?? []).map(a => [a.Name!, a.Value!]));
function deny(code: string): never { throw new Error(code); }
function ownedUsername(username: string) { if (!/^email-[a-f0-9-]{36}$/.test(username)) deny('SIGNUP_SESSION_EXPIRED'); }

/** This adapter never sets email_verified=true or phone_number_verified=true administratively. */
export function nativeEmailSignup(cognito: { send(command: any): Promise<any> }, pool: () => string, client: () => string) {
  return {
    async provision(p: EmailSignupPayload): Promise<string> {
      ownedUsername(p.username);
      try {
        const a = attrs((await cognito.send(new AdminGetUserCommand({ UserPoolId: pool(), Username: p.username }))).UserAttributes);
        if (a.email !== p.email || a.phone_number !== p.phone || a.email_verified === 'true' || a.phone_number_verified === 'true') deny('SIGNUP_SESSION_EXPIRED');
      } catch (e: any) {
        if (e.name !== 'UserNotFoundException') throw e;
        await cognito.send(new AdminCreateUserCommand({ UserPoolId: pool(), Username: p.username, MessageAction: 'SUPPRESS', ForceAliasCreation: false, TemporaryPassword: p.privatePassword,
          UserAttributes: [{ Name: 'email', Value: p.email }, { Name: 'email_verified', Value: 'false' }, { Name: 'phone_number', Value: p.phone }, { Name: 'phone_number_verified', Value: 'false' }, { Name: 'given_name', Value: 'Pending' }, { Name: 'family_name', Value: 'Verification' }, { Name: 'custom:otp_channel', Value: 'EMAIL' }] }));
      }
      await cognito.send(new AdminSetUserPasswordCommand({ UserPoolId: pool(), Username: p.username, Password: p.privatePassword, Permanent: true }));
      const auth = await cognito.send(new InitiateAuthCommand({ ClientId: client(), AuthFlow: 'USER_PASSWORD_AUTH', AuthParameters: { USERNAME: p.username, PASSWORD: p.privatePassword } }));
      return auth.AuthenticationResult?.AccessToken ?? deny('SIGNUP_EMAIL_UNAVAILABLE');
    },
    async sendCode(accessToken: string) { await cognito.send(new GetUserAttributeVerificationCodeCommand({ AccessToken: accessToken, AttributeName: 'email' })); },
    async verifyEmail(accessToken: string, email: string, code: string) {
      const before = attrs((await cognito.send(new GetUserCommand({ AccessToken: accessToken }))).UserAttributes);
      if (before.email !== email || before.phone_number_verified === 'true') deny('SIGNUP_SESSION_EXPIRED');
      if (before.email_verified !== 'true') await cognito.send(new VerifyUserAttributeCommand({ AccessToken: accessToken, AttributeName: 'email', Code: code }));
      const after = attrs((await cognito.send(new GetUserCommand({ AccessToken: accessToken }))).UserAttributes);
      if (after.email !== email || after.email_verified !== 'true' || after.phone_number_verified === 'true') deny('SIGNUP_EMAIL_UNVERIFIED');
    },
    async handoff(username: string, password: string) {
      ownedUsername(username);
      const a = attrs((await cognito.send(new AdminGetUserCommand({ UserPoolId: pool(), Username: username }))).UserAttributes);
      if (a.email_verified !== 'true' || a.phone_number_verified === 'true') deny('SIGNUP_EMAIL_UNVERIFIED');
      await cognito.send(new AdminSetUserPasswordCommand({ UserPoolId: pool(), Username: username, Password: password, Permanent: true }));
    },
    async cleanup(p: EmailSignupPayload) {
      ownedUsername(p.username);
      try {
        const a = attrs((await cognito.send(new AdminGetUserCommand({ UserPoolId: pool(), Username: p.username }))).UserAttributes);
        if (a.email === p.email && a.phone_number === p.phone && a.email_verified !== 'true' && a.phone_number_verified !== 'true' && a['custom:otp_channel'] === 'EMAIL') await cognito.send(new AdminDeleteUserCommand({ UserPoolId: pool(), Username: p.username }));
      } catch (e: any) { if (e.name !== 'UserNotFoundException') throw new Error('SIGNUP_CLEANUP_FAILED'); }
    },
  };
}
