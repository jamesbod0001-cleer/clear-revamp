/**
 * Nigerian federal public holidays, for counting working days (complaint replies). Fixed dates and Easter are worked
 * out; the Islamic holidays follow the moon and are declared by the Federal Government shortly before, so the dates
 * below are the published estimates: when the Ministry of Interior declares a different day, change it here (and in
 * cleer_rules.dart, if the app counts it). A holiday on a Saturday or Sunday is taken on the next working day, as the
 * Government usually declares.
 */
const FIXED = ['01-01', '05-01', '06-12', '10-01', '12-25', '12-26'];
/** Eid el-Fitr (2 days), Eid el-Kabir (2 days), Id el-Maulud: estimates until declared. */
export const NG_MOON_HOLIDAYS: Record<number, string[]> = {
  2026: ['2026-03-20', '2026-03-21', '2026-05-27', '2026-05-28', '2026-08-26'],
  2027: ['2027-03-10', '2027-03-11', '2027-05-17', '2027-05-18', '2027-08-15'],
};

const iso = (d: Date) => d.toISOString().slice(0, 10);
const addDays = (d: Date, n: number) => new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + n));

/** Easter Sunday (Gregorian), by the anonymous algorithm. */
export function easterSunday(year: number): Date {
  const a = year % 19, b = Math.floor(year / 100), c = year % 100, d = Math.floor(b / 4), e = b % 4;
  const f = Math.floor((b + 8) / 25), g = Math.floor((b - f + 1) / 3), h = (19 * a + b - d - g + 15) % 30;
  const i = Math.floor(c / 4), k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7, m = Math.floor((a + 11 * h + 22 * l) / 451);
  const month = Math.floor((h + l - 7 * m + 114) / 31), day = ((h + l - 7 * m + 114) % 31) + 1;
  return new Date(Date.UTC(year, month - 1, day));
}

const cache = new Map<number, Set<string>>();
/** Every day off in a year (yyyy-mm-dd), weekend holidays moved to the next free working day. */
export function nigerianHolidays(year: number): Set<string> {
  const hit = cache.get(year);
  if (hit) return hit;
  const easter = easterSunday(year);
  const named = [...FIXED.map(md => `${year}-${md}`), iso(addDays(easter, -2)), iso(addDays(easter, 1)), ...(NG_MOON_HOLIDAYS[year] ?? [])].sort();
  const off = new Set<string>();
  for (const day of named) {
    let d = new Date(`${day}T00:00:00Z`);
    // Taken on the next weekday that is not already off.
    while (d.getUTCDay() === 0 || d.getUTCDay() === 6 || off.has(iso(d))) d = addDays(d, 1);
    off.add(iso(d));
  }
  cache.set(year, off);
  return off;
}

/** Is this Lagos calendar day (yyyy-mm-dd) a working day? */
export function isNigerianWorkingDay(day: string): boolean {
  const d = new Date(`${day}T00:00:00Z`);
  return d.getUTCDay() !== 0 && d.getUTCDay() !== 6 && !nigerianHolidays(d.getUTCFullYear()).has(day);
}
