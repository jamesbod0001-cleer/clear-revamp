import { AdminGetUserCommand, AdminListDevicesCommand } from '@aws-sdk/client-cognito-identity-provider';
import { RULES } from './rules';

/**
 * Keeps a phone number on the account that is using it.
 *
 * Cognito moves a phone number's sign-in to whichever account last proves it holds the number with a texted code:
 * a sign-up confirmed with ForceAliasCreation ("start fresh", number-recovery.ts), and also a signed-in account that
 * adds the number and verifies it, which no Cleer screen asks about. Either way the account that had the number can
 * no longer sign in with it, and nobody is told.
 *
 * That is right for a number the network gave to someone new after its last owner stopped using it, and wrong in
 * every other case: the owner signing up again by mistake on a second phone, or someone who has got hold of a code
 * for the number (a swapped SIM, a code read out to a scammer). So before a code that would prove the number is sent
 * or confirmed for another account, the account holding it is checked, and the move is refused when that account:
 *   - has the same email as the one asking (OWN_ACCOUNT: it is the same person, who should log in instead), or
 *   - was opened, signed in to on a device, or changed within RULES.security.numberInUseWindowMs (IN_USE).
 *
 * Only the sign-in service is asked, so the sign-in triggers (which cannot reach the database) use it as well.
 * When the sign-in service can't be asked, the move is refused: a person turned away can try again, an account
 * taken can't be untaken.
 */
type Cognito = { send(command: any): Promise<any> };
export type NumberMoveRefusal = 'OWN_ACCOUNT' | 'IN_USE';

const attribute = (user: any, name: string): string | undefined =>
  (user?.UserAttributes ?? user?.Attributes ?? []).find((a: any) => a.Name === name)?.Value;
const time = (value: unknown) => (value == null ? NaN : +new Date(value as any));
const sameEmail = (a?: string, b?: string) => !!a && !!b && a.trim().toLowerCase() === b.trim().toLowerCase();

/** The words a refused person sees, by code. The app shows its own translated sentence for each code. */
export const NUMBER_MOVE_TEXT: Record<NumberMoveRefusal, string> = {
  OWN_ACCOUNT: 'You already have a Cleer account on this number. Log in to it instead. If you forgot your password, use Forgot password.',
  IN_USE: 'This number is on a Cleer account that is still in use, so it can’t be moved to a new account. Log in to that account, or contact Cleer Support.',
};

/**
 * Why `phone` may not move to the account asking (`requester`), or null when it may: nobody signs in with it, the
 * asker already does, the holder is switched off, or the holder has been unused for the whole window.
 */
export async function numberMoveRefusal(cognito: Cognito, poolId: string, phone: string,
  requester: { sub?: string | null; email?: string | null }, now: number = Date.now()): Promise<NumberMoveRefusal | null> {
  if (!/^\+[1-9]\d{7,14}$/.test(phone ?? '')) return null;
  let holder: any;
  try {
    holder = await cognito.send(new AdminGetUserCommand({ UserPoolId: poolId, Username: phone }));
  } catch (e: any) {
    if (e?.name === 'UserNotFoundException') return null;
    throw e;
  }
  const holderSub = attribute(holder, 'sub');
  if (!holderSub || holderSub === requester.sub) return null;
  // A number only signs in to an account where it is verified; an unverified copy on an abandoned sign-up holds nothing.
  if (attribute(holder, 'phone_number') !== phone || attribute(holder, 'phone_number_verified') !== 'true') return null;
  if (sameEmail(attribute(holder, 'email'), requester.email ?? undefined)) return 'OWN_ACCOUNT';
  if (holder.Enabled === false) return null;

  return await accountInUse(cognito, poolId, holder, now) ? 'IN_USE' : null;
}

/**
 * Whether a Cognito account (as AdminGetUser returns it) has been used within RULES.security.numberInUseWindowMs:
 * created or changed, or a phone signed in to it. Start fresh and ID recovery both leave such an account alone.
 */
export async function accountInUse(cognito: Cognito, poolId: string, user: any, now: number = Date.now()): Promise<boolean> {
  const since = now - RULES.security.numberInUseWindowMs;
  const recent = (value: unknown) => time(value) >= since;
  if (recent(user.UserCreateDate) || recent(user.UserLastModifiedDate)) return true;
  let token: string | undefined, seen = 0;
  do {
    const page = await cognito.send(new AdminListDevicesCommand({ UserPoolId: poolId, Username: user.Username, Limit: 60, PaginationToken: token }));
    for (const d of page.Devices ?? []) {
      if (recent(d.DeviceLastAuthenticatedDate) || recent(d.DeviceLastModifiedDate) || recent(d.DeviceCreateDate)) return true;
    }
    seen += page.Devices?.length ?? 0;
    token = page.PaginationToken;
  } while (token && seen < 300);
  return false;
}

export const EMAIL_REGISTERED_TEXT = 'An account already uses these contact details. Log in or reset your password.';

/**
 * Whether a sign-up's email is already proven on another account that is switched on. The phone check above can't
 * see an account opened by email whose phone was never verified (30 Dec: the same person signed up again by phone
 * with the same email and got a second, empty account), but that account's verified email still signs in to it.
 * A switched-off account is left out, as for numbers: a closed account's contacts may start again.
 */
export async function emailAlreadyRegistered(cognito: Cognito, poolId: string, email: unknown): Promise<boolean> {
  const typed = typeof email === 'string' ? email.trim() : '';
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(typed)) return false;
  let holder: any;
  try {
    holder = await cognito.send(new AdminGetUserCommand({ UserPoolId: poolId, Username: typed }));
  } catch (e: any) {
    if (e?.name === 'UserNotFoundException') return false;
    throw e;
  }
  return attribute(holder, 'email_verified') === 'true' && sameEmail(attribute(holder, 'email'), typed) && holder.Enabled !== false;
}

/** Throws "EMAIL_ALREADY_REGISTERED: sentence" when the sign-up's email already signs in to an account in use. */
export async function refuseRegisteredEmail(cognito: Cognito, poolId: string, email: unknown) {
  if (await emailAlreadyRegistered(cognito, poolId, email)) throw new Error(`EMAIL_ALREADY_REGISTERED: ${EMAIL_REGISTERED_TEXT}`);
}

/** Throws "CODE: sentence" when the number may not move; the app reads the code (amplify_auth_exception_handler.dart). */
export async function refuseNumberMove(cognito: Cognito, poolId: string, phone: string,
  requester: { sub?: string | null; email?: string | null }, now?: number) {
  const refusal = await numberMoveRefusal(cognito, poolId, phone, requester, now);
  if (refusal) throw new Error(`NUMBER_${refusal}: ${NUMBER_MOVE_TEXT[refusal]}`);
}
