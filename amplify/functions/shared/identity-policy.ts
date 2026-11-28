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

/** Never use name/DOB or a per-request reference as a cross-ID identity key. */
export function canonicalNin(idType: 'NIN' | 'BVN', input: string, result: NinResult): string | null {
  const value = idType === 'NIN' ? input : result.nin;
  return typeof value === 'string' && /^\d{11}$/.test(value) ? value : null;
}

export async function claimIdentity(client: any, hash: string, userId: string): Promise<boolean> {
  const claimed = await client.models.IdentityClaim.create({ id: hash, userId, createdAt: new Date().toISOString() });
  if (!claimed.errors?.length && claimed.data) return true;
  const current = await client.models.IdentityClaim.get({ id: hash });
  return !current.errors?.length && current.data?.userId === userId;
}
