import { ConditionalCheckFailedException } from '@aws-sdk/client-dynamodb';
import { UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { hmac, lagosDay } from './limits';
import { attemptDecision } from './identity-attempts';
import { identityOwner } from './identity-verification-flow';
import { personClaimId, personKey, personVariantClaimId, personVariantKey, providerBirthDate } from './identity-policy';
import { listAll } from './list-all';
import { DojahError } from './providers/dojah';
import type { IdentityProvider } from './providers/identity-provider';

/**
 * "Is this you?" before the selfie (design step P008). A lookup of the NIN or BVN without a selfie, shown masked:
 * initials only, an age band, the state, the last 3 digits. The full name is still shown only after the face match
 * (verifyIdentityRequest), so typing someone else's number never reveals whose it is.
 *
 * Each lookup is a paid provider call and the selfie check that follows is a second one: the selfie endpoint is what
 * matches the face, so this lookup cannot stand in for it. Hence a small daily cap of its own, and the same attempt
 * budget as verification: someone locked out or out of attempts gets nothing here either.
 */
export const PREVIEWS_PER_DAY = 3;

/** Every refusal looks the same, whatever the reason: the app goes straight on to the selfie. */
export const NO_PREVIEW = Object.freeze({ found: false });

export type IdentityPreview = { found: true; maskedName: string; ageBand?: string; state?: string; idLast3: string } | typeof NO_PREVIEW;

type Store = { send: (command: any) => Promise<any> };
type Dependencies = {
  pepper: string;
  previousPepper?: string;
  provider: () => Promise<IdentityProvider> | IdentityProvider;
  /** The table beside the other per-user security records (ACCOUNT_SECURITY_TABLE). Without one, no lookups. */
  store: Store;
  table?: string;
  alert: (code: string, status?: number, detail?: string) => void;
  now?: number;
};

/** "TUNDE ADEWALE BAKARE" -> "T**** A**** B****". A fixed number of stars, so the length of each name is not shown. */
export function maskName(...parts: (string | null | undefined)[]): string {
  return parts.flatMap(p => String(p ?? '').trim().split(/\s+/)).filter(Boolean)
    .map(word => `${word.charAt(0).toLocaleUpperCase('en')}****`).join(' ');
}

/** "30–39" for someone 35 today (Lagos time), or undefined when the provider's date cannot be read. */
export function ageBand(dob: unknown, now = Date.now()): string | undefined {
  const born = providerBirthDate(dob);
  if (!born) return undefined;
  const lagos = new Date(now + 3_600_000);
  const [y, m, d] = [lagos.getUTCFullYear(), lagos.getUTCMonth() + 1, lagos.getUTCDate()];
  const age = y - born.year - Number(m < born.month || (m === born.month && d < born.day));
  if (!(age >= 0 && age < 130)) return undefined;
  const low = Math.floor(age / 10) * 10;
  return `${low}–${low + 9}`;
}

const cleanState = (value: unknown) => {
  if (typeof value !== 'string') return undefined;
  const s = value.trim().replace(/\s+state$/i, '');
  return /^[\p{L} .'-]{2,40}$/u.test(s) ? s.toLowerCase().replace(/\b\p{L}/gu, c => c.toUpperCase()) : undefined;
};

/**
 * Takes one of today's lookups. False when they are used up or there is nowhere to count them (paid calls never go
 * uncounted). The row expires on its own two days later.
 */
export async function claimPreview(sub: string, store: Store, table: string | undefined, now = Date.now()): Promise<boolean> {
  if (!table || !sub) return false;
  try {
    await store.send(new UpdateCommand({
      TableName: table, Key: { id: `IDPREVIEW#${sub}#${lagosDay(now)}` },
      UpdateExpression: 'ADD tries :one SET expiresAt = :exp',
      ConditionExpression: 'attribute_not_exists(tries) OR tries < :max',
      ExpressionAttributeValues: { ':one': 1, ':max': PREVIEWS_PER_DAY, ':exp': Math.ceil(now / 1000) + 2 * 86_400 },
    }));
    return true;
  } catch (error) {
    if (error instanceof ConditionalCheckFailedException || (error as any)?.name === 'ConditionalCheckFailedException') return false;
    throw error;
  }
}

export async function previewIdentityRequest(client: any, sub: string, input: { nin: string; idType?: string | null }, deps: Dependencies): Promise<IdentityPreview> {
  const idType = input.idType === 'BVN' ? 'BVN' : 'NIN';
  const identifier = String(input.nin ?? '').trim();
  if (!/^\d{11}$/.test(identifier) || !deps.pepper) return NO_PREVIEW;
  const now = deps.now ?? Date.now();
  const user = (await client.models.User.get({ id: sub })).data;
  // A verified account's legal name is already locked: there is nothing to confirm.
  if (!user || ['FROZEN', 'CLOSED'].includes(user.accountStatus) || ['NIN', 'BUSINESS'].includes(user.kycTier)) return NO_PREVIEW;
  const week = await listAll<any>(nextToken => client.models.IdentityVerification.identityVerificationsByUser(
    { userId: sub, createdAt: { ge: new Date(now - 7 * 86_400_000).toISOString() } }, { nextToken }));
  const lock = (await client.models.IdentityLock.get({ id: sub })).data;
  if (attemptDecision(week, lock, now).action !== 'ALLOW') return NO_PREVIEW;
  // Counted before anything else is looked at, so the cap also covers asking whether a number is on Cleer.
  if (!await claimPreview(sub, deps.store, deps.table, now)) return NO_PREVIEW;

  const presented = idType === 'BVN' ? `BVN:${identifier}` : identifier;
  const hashes = [hmac(presented, deps.pepper), deps.previousPepper ? hmac(presented, deps.previousPepper) : null];
  if (await identityOwner(client, sub, hashes)) return NO_PREVIEW;

  let record: { found: boolean; firstName?: string; middleName?: string; lastName?: string; dob?: string; state?: string };
  try {
    const provider = await deps.provider();
    const lookup = idType === 'BVN' ? provider.lookupBvn?.bind(provider) : provider.lookupNin?.bind(provider);
    if (!lookup) return NO_PREVIEW;
    record = await lookup(identifier);
  } catch (error) {
    // Never the number or the name: only the status and the provider's masked reason.
    const status = error instanceof DojahError ? error.status : undefined;
    deps.alert(status === 402 ? 'DOJAH_WALLET_LOW' : status === 401 || status === 403 ? 'DOJAH_CONFIGURATION_ERROR' : 'IDENTITY_PREVIEW_UNAVAILABLE',
      status, error instanceof DojahError ? error.detail : error instanceof Error ? error.name : undefined);
    return NO_PREVIEW;
  }
  if (!record.found || !record.firstName?.trim() || !record.lastName?.trim()) return NO_PREVIEW;
  // The same person (name and date of birth) is already verified on another account, through the other ID.
  const personIds = [personKey(record.firstName, record.lastName, record.dob), personVariantKey(record.firstName, record.lastName, record.dob)]
    .map((key, i) => key ? (i === 0 ? personClaimId : personVariantClaimId)(hmac(key, deps.pepper)) : null).filter((id): id is string => !!id);
  for (const id of personIds) {
    const claim = (await client.models.IdentityClaim.get({ id })).data;
    if (claim && claim.userId !== sub) return NO_PREVIEW;
  }
  return {
    found: true,
    maskedName: maskName(record.firstName, record.middleName, record.lastName),
    ...(ageBand(record.dob, now) ? { ageBand: ageBand(record.dob, now) } : {}),
    ...(cleanState(record.state) ? { state: cleanState(record.state) } : {}),
    idLast3: identifier.slice(-3),
  };
}
