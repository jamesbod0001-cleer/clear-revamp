export const naira = n => '₦' + Math.round(n || 0).toLocaleString('en-NG');

const two = n => String(n).padStart(2, '0');
export const clock = ms => {
  const s = Math.max(0, Math.floor(ms / 1000));
  return `${Math.floor(s / 3600)}h ${two(Math.floor((s % 3600) / 60))}m ${two(s % 60)}s`;
};

const LAGOS = 'Africa/Lagos';
const time = (d, tz) => d.toLocaleTimeString('en-GB', { hour: 'numeric', minute: '2-digit', hour12: true, timeZone: tz }).replace(' ', '').toLowerCase();
const ymd = (d, tz) => d.toLocaleDateString('en-CA', { timeZone: tz });

/** "Today, 4:12pm" / "Tomorrow, 9:05am" / "Mon 2 Nov, 9:05am" in the given time zone. */
export function dayTime(d, tz = LAGOS, now = new Date()) {
  const t = ymd(d, tz), today = ymd(now, tz), tomorrow = ymd(new Date(now.getTime() + 86_400_000), tz);
  const day = t === today ? 'Today' : t === tomorrow ? 'Tomorrow' : d.toLocaleDateString('en-GB', { weekday: 'short', day: 'numeric', month: 'short', timeZone: tz });
  return `${day}, ${time(d, tz)}`;
}

export const deviceTz = () => Intl.DateTimeFormat().resolvedOptions().timeZone;
export const isLagosTz = tz => {
  const d = new Date();
  return d.toLocaleString('en-US', { timeZone: tz }) === d.toLocaleString('en-US', { timeZone: LAGOS });
};
