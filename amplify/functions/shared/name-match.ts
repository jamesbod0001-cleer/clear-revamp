/** Name matching for NIN ↔ account name and bank account ↔ legal name. Order-insensitive, tolerant of middle names. */
const norm = (s: string) => s.toUpperCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^A-Z ]/g, ' ').split(/\s+/).filter(Boolean);

function lev(a: string, b: string) {
  const dp = Array.from({ length: a.length + 1 }, (_, i) => [i, ...Array(b.length).fill(0)]);
  for (let j = 1; j <= b.length; j++) dp[0][j] = j;
  for (let i = 1; i <= a.length; i++) for (let j = 1; j <= b.length; j++)
    dp[i][j] = Math.min(dp[i - 1][j] + 1, dp[i][j - 1] + 1, dp[i - 1][j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
  return dp[a.length][b.length];
}

const tokenSim = (a: string, b: string) => 1 - lev(a, b) / Math.max(a.length, b.length, 1);

/** Score 0..1: every token of the shorter name must closely match a token in the longer one. */
export function nameMatchScore(a: string, b: string): number {
  const A = norm(a), B = norm(b);
  if (!A.length || !B.length) return 0;
  const [short, long] = A.length <= B.length ? [A, B] : [B, A];
  const scores = short.map(t => Math.max(...long.map(u => tokenSim(t, u))));
  // One shared word (a common surname) isn't a match, and one close word can't average out a wrong one.
  if (short.length < 2 && long.length >= 2) return Math.min(...scores) * 0.5;
  return Math.min(...scores);
}

export const NAME_MATCH_AUTO = 0.85;   // auto-approve
export const NAME_MATCH_REVIEW = 0.6;  // between → manual review; below → fail

/** Account names must contain the verified first name and surname. Middle names and order are optional. */
export function identityNamesMatch(account: string, first: string, last: string) {
  const expected = [...norm(first), ...norm(last)];
  const words = norm(account);
  if (!norm(first).length || !norm(last).length) return false;
  return expected.every(word => {
    const index = words.indexOf(word);
    if (index < 0) return false;
    words.splice(index, 1);
    return true;
  });
}

export const businessNamesMatch = (entered: string, registered: string) => {
  const tokens = (name: string) => norm(name).map(word => word === 'LTD' ? 'LIMITED' : word).join(' ');
  return !!tokens(entered) && tokens(entered) === tokens(registered);
};
