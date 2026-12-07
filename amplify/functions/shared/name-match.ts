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

/**
 * Banks write the same name in their own way: "Nun-Dada" as "Nundada", or a middle name as "N". `expected` matches
 * `given` when every expected word is found in it as a whole word, as part of joined words, or (once at most) as an
 * initial. At least two words must match in full on both sides, so an initial or one joined surname can never carry
 * the match alone. Extra words in `given` (middle names) are fine.
 */
function sameNameBankStyle(expected: string[], given: string[]): boolean {
  const without = (list: string[], picked: number[]) => list.filter((_, i) => !picked.includes(i));
  const go = (xs: string[], ys: string[], fullX: number, fullY: number, initials: number): boolean => {
    if (!xs.length) return fullX >= 2 && fullY >= 2 && initials <= 1;
    const [x, ...rest] = xs;
    const exact = ys.indexOf(x);
    if (exact >= 0 && go(rest, without(ys, [exact]), fullX + 1, fullY + 1, initials)) return true;
    // One expected word written as two or three words by the bank ("NUNDADA" on file, "NUN DADA" at the bank).
    for (let i = 0; i < ys.length; i++) for (let j = 0; j < ys.length; j++) {
      if (i === j || ys[i].length < 2 || ys[j].length < 2) continue;
      if (ys[i] + ys[j] === x && go(rest, without(ys, [i, j]), fullX + 1, fullY + 2, initials)) return true;
      for (let k = 0; k < ys.length; k++) {
        if (k === i || k === j || ys[k].length < 2) continue;
        if (ys[i] + ys[j] + ys[k] === x && go(rest, without(ys, [i, j, k]), fullX + 1, fullY + 3, initials)) return true;
      }
    }
    // Two or three expected words joined into one by the bank ("NUN DADA" on file, "NUNDADA" at the bank).
    if (x.length >= 2) for (let i = 0; i < rest.length; i++) {
      if (rest[i].length < 2) continue;
      for (const joined of [x + rest[i], rest[i] + x]) {
        const y = ys.indexOf(joined);
        if (y >= 0 && go(without(rest, [i]), without(ys, [y]), fullX + 2, fullY + 1, initials)) return true;
      }
      for (let j = 0; j < rest.length; j++) {
        if (j === i || rest[j].length < 2) continue;
        for (const joined of [x + rest[i] + rest[j], rest[i] + x + rest[j], rest[i] + rest[j] + x]) {
          const y = ys.indexOf(joined);
          if (y >= 0 && go(without(rest, [i, j]), without(ys, [y]), fullX + 3, fullY + 1, initials)) return true;
        }
      }
    }
    // An initial on either side ("NUN" on file, "N" at the bank).
    if (!initials) for (let i = 0; i < ys.length; i++) {
      const initial = (x.length === 1) !== (ys[i].length === 1) && x[0] === ys[i][0];
      if (initial && go(rest, without(ys, [i]), fullX, fullY, 1)) return true;
    }
    return false;
  };
  return go(expected, given, 0, 0, 0);
}

/** Score 0..1: every token of the shorter name must closely match a token in the longer one. */
export function nameMatchScore(a: string, b: string): number {
  const A = norm(a), B = norm(b);
  if (!A.length || !B.length) return 0;
  const [short, long] = A.length <= B.length ? [A, B] : [B, A];
  const scores = short.map(t => Math.max(...long.map(u => tokenSim(t, u))));
  // One shared word (a common surname) isn't a match, and one close word can't average out a wrong one.
  const score = short.length < 2 && long.length >= 2 ? Math.min(...scores) * 0.5 : Math.min(...scores);
  // The same name in a bank's spelling (joined words, one initial) counts as a match, just above the auto mark.
  return score < 0.9 && (sameNameBankStyle(A, B) || sameNameBankStyle(B, A)) ? 0.9 : score;
}

export const NAME_MATCH_AUTO = 0.85;   // auto-approve
export const NAME_MATCH_REVIEW = 0.6;  // between → manual review; below → fail

/**
 * Account names must contain the verified first name and surname. Middle names and order are optional, and the
 * bank's spelling of the same name is accepted (see sameNameBankStyle).
 */
export function identityNamesMatch(account: string, first: string, last: string) {
  if (!norm(first).length || !norm(last).length) return false;
  return sameNameBankStyle([...norm(first), ...norm(last)], norm(account));
}

/** True when two names are the same once case, accents, punctuation and spacing are ignored. */
export const sameNameText = (a: string, b: string) => !!norm(a).length && norm(a).join(' ') === norm(b).join(' ');

export const businessNamesMatch = (entered: string, registered: string) => {
  const tokens = (name: string) => norm(name).map(word => word === 'LTD' ? 'LIMITED' : word).join(' ');
  return !!tokens(entered) && tokens(entered) === tokens(registered);
};
