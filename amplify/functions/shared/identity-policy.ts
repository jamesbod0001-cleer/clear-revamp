import type { NinResult } from './providers/identity-provider';

/** Provider dates only: ISO, Dojah's DD-Mon-YYYY (BVN), or DD-MM-YYYY (NIN). */
export function providerBirthDate(value: unknown): { year: number; month: number; day: number } | null {
  if (typeof value !== 'string') return null;
  const s = value.trim();
  let year: number, month: number, day: number;
  let match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(s);
  if (match) [, year, month, day] = match.map(Number);
  else {
    match = /^(\d{1,2})-([A-Za-z]{3}|\d{2})-(\d{4})$/.exec(s);
    if (!match) return null;
    day = Number(match[1]); year = Number(match[3]);
    month = /^\d+$/.test(match[2]) ? Number(match[2]) : ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'].indexOf(match[2].toLowerCase()) + 1;
  }
  if (year < 1900 || month < 1 || month > 12 || day < 1) return null;
  const date = new Date(Date.UTC(year, month - 1, day));
  return date.getUTCFullYear() === year && date.getUTCMonth() === month - 1 && date.getUTCDate() === day ? { year, month, day } : null;
}

export function ageRejection(dob: unknown, now = new Date()): 'DOB_UNVERIFIED' | 'UNDERAGE' | null {
  const born = providerBirthDate(dob);
  if (!born) return 'DOB_UNVERIFIED';
  const lagos = new Date(now.getTime() + 3_600_000);
  const today = [lagos.getUTCFullYear(), lagos.getUTCMonth() + 1, lagos.getUTCDate()];
  if (born.year > today[0] || (born.year === today[0] && (born.month > today[1] || (born.month === today[1] && born.day > today[2])))) return 'DOB_UNVERIFIED';
  const age = today[0] - born.year - Number(today[1] < born.month || (today[1] === born.month && today[2] < born.day));
  return age < 18 ? 'UNDERAGE' : null;
}

export function identityEvidenceRejection(result: NinResult, now = new Date()): string | null {
  if (!result.firstName?.trim() || !result.lastName?.trim()) return 'PROVIDER_INCOMPLETE';
  const age = ageRejection(result.dob, now);
  if (age) return age;
  if (result.livenessPassed === false || (result.livenessPassed == null &&
      (!Number.isFinite(result.livenessScore) || result.livenessScore! < 0.8 || result.livenessScore! > 1))) return 'LIVENESS_FAILED';
  if (!Number.isFinite(result.faceMatchScore) || result.faceMatchScore! < 0 || result.faceMatchScore! > 1) return 'FACE_MISMATCH';
  return null;
}

/**
 * The ID a verification is claimed by. A NIN is its own key. A BVN is keyed by the NIN its record carries when there
 * is one, and otherwise by the BVN itself: Dojah's BVN replies carry no NIN (its docs, 11 Dec 2026), so requiring one
 * failed every BVN check. A person who verified by BVN and then tries their NIN on another account is caught by
 * personKey below instead.
 */
export function canonicalNin(idType: 'NIN' | 'BVN', input: string, result: NinResult): string {
  if (idType === 'NIN') return input;
  return typeof result.nin === 'string' && /^\d{11}$/.test(result.nin) ? result.nin : `BVN:${input}`;
}

/**
 * The same person across a NIN and a BVN: first and last name (in either order, letters only) and date of birth from
 * the register. Not proof of identity on its own (two people can share both), so a match sends the check to a
 * reviewer and never refuses it outright. Null when the register gave no readable date of birth or name.
 */
export function personKey(first: string | undefined, last: string | undefined, dob: unknown): string | null {
  const born = providerBirthDate(dob);
  const names = [first, last].map(n => String(n ?? '').toUpperCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^A-Z]/g, ''));
  if (!born || names.some(n => !n)) return null;
  const date = `${born.year}-${String(born.month).padStart(2, '0')}-${String(born.day).padStart(2, '0')}`;
  return `PERSON|${names.sort().join('|')}|${date}`;
}

/** Lower-confidence surname, first initial and date match. A collision requires review. */
export function personVariantKey(first: string | undefined, last: string | undefined, dob: unknown): string | null {
  const born = providerBirthDate(dob);
  const normalize = (name: string | undefined) => String(name ?? '').toUpperCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^A-Z]/g, '');
  const initial = normalize(first)[0], surname = normalize(last);
  return born && initial && surname ? `PERSON_VARIANT|${initial}|${surname}|${born.year}-${born.month}-${born.day}` : null;
}
export const personVariantClaimId = (hash: string) => `PERSON_VARIANT#${hash}`;

/** The IdentityClaim row a person key is held under. */
export const personClaimId = (hash: string) => `PERSON#${hash}`;

export async function claimIdentity(client: any, hash: string, userId: string): Promise<boolean> {
  const claimed = await client.models.IdentityClaim.create({ id: hash, userId, createdAt: new Date().toISOString() });
  if (!claimed.errors?.length && claimed.data) return true;
  const current = await client.models.IdentityClaim.get({ id: hash });
  return !current.errors?.length && current.data?.userId === userId;
}
