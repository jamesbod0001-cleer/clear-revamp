/**
 * Back-4-Notifications: how a notice reads on the lock screen. Every message says what happened, the amount and what
 * to do next; no guilt ("We miss you"); no amount hidden behind a tap.
 *
 * The push title stays "Cleer": transaction details are kept out of titles (message-branding.ts). So the body leads
 * with the heading as its first sentence, then the details: "Payout sent. ₦22,500 sent to your bank account."
 */
const END = /[.!?…:]$/;

export function pushText(heading: unknown, supportingText: unknown): string {
  const h = String(heading ?? '').replace(/\s+/g, ' ').trim();
  const t = String(supportingText ?? '').replace(/\s+/g, ' ').trim();
  if (!h) return t;
  if (!t) return h;
  return `${END.test(h) ? h : `${h}.`} ${t}`;
}

const GUILT = [/\bwe miss you\b/i, /\bmissed you\b/i, /\bit[’']s been a while\b/i, /\bcome back\b/i, /\bdon[’']t miss out\b/i];

/**
 * What breaks the wording rules, for tests and checks: GUILT (a "we miss you" line), AMOUNT_HIDDEN (the notice carries
 * an amount that neither the heading nor the text shows) and EMPTY.
 */
export function notificationCopyIssues(n: { heading?: string | null; supportingText?: string | null; formattedAmount?: string | null }) {
  const all = `${n.heading ?? ''} ${n.supportingText ?? ''}`;
  const issues: ('GUILT' | 'AMOUNT_HIDDEN' | 'EMPTY')[] = [];
  if (!all.trim()) issues.push('EMPTY');
  if (GUILT.some(r => r.test(all))) issues.push('GUILT');
  const amount = (n.formattedAmount ?? '').trim();
  if (amount && !all.includes(amount) && !all.includes(amount.replace(/\.00$/, ''))) issues.push('AMOUNT_HIDDEN');
  return issues;
}
