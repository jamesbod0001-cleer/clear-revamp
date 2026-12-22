import { SESv2Client, SendEmailCommand } from '@aws-sdk/client-sesv2';
import { fail } from './auth.utils';
import { cleerFromAddress } from './message-branding';
import { publicWebBase } from './public-web-base';
import { withinRateLimit } from './rate-limit';

/** The documents on Terms & policies, in the app's order (packages/cleer_core/lib/data/policies.dart). */
export const POLICY_DOCS: [string, string][] = [
  ['tos', 'Terms of service'], ['fees', 'Fees'], ['verify', 'Verification & limits'], ['prohibited', 'Prohibited items'],
  ['escrow', 'How escrow & release work'], ['dispute', 'Dispute policy'], ['refunds', 'Refunds & returns'], ['delivery', 'Delivery & evidence'],
  ['links', 'Payment links & storefronts'], ['levels', 'Seller badge & Cleer Levels'], ['referral', 'Referral terms'],
  ['privacy', 'Privacy policy'], ['security', 'Account security'],
];

/** The email: each document with its link on this environment's public site. Plain text. */
export function policiesEmailText(base: string): string {
  const lines = POLICY_DOCS.map(([key, title]) => `• ${title}: ${base}/policy/${key}`);
  return `Here are Cleer's terms and policies, as you asked:\n\n${lines.join('\n')}\n\nThe latest version is always in the app under Profile → Terms & policies.`;
}

type Deps = { send?: (to: string, subject: string, text: string) => Promise<unknown>; limit?: typeof withinRateLimit; source?: Record<string, string | undefined> };

/**
 * Terms & policies → "Email me a copy": the list of documents with their links, to the person's own verified email.
 * A few a day, so the button can't be used to flood an inbox.
 */
export async function policiesEmail(me: { email?: string | null; isEmailVerified?: boolean | null } | null | undefined, sub: string, _p: unknown, deps: Deps = {}) {
  const source = deps.source ?? process.env;
  if (!me?.email) fail('NO_EMAIL', 'Add an email in Profile first.');
  if (me.isEmailVerified !== true) fail('EMAIL_NOT_VERIFIED', 'Confirm your email in Profile first.');
  const from = source.NOTIFICATION_FROM_EMAIL;
  const base = publicWebBase(source);
  if (!from || !base) fail('EMAIL_UNAVAILABLE', 'Email isn’t available just now. Try again later.');
  if (!(await (deps.limit ?? withinRateLimit)('policiesEmail', sub, 3, 86_400))) fail('TOO_MANY', 'We’ve sent this a few times today. Check your inbox.');
  const send = deps.send ?? ((to, subject, text) => new SESv2Client({}).send(new SendEmailCommand({ FromEmailAddress: cleerFromAddress(from!), Destination: { ToAddresses: [to] },
    Content: { Simple: { Subject: { Data: subject, Charset: 'UTF-8' }, Body: { Text: { Data: text, Charset: 'UTF-8' } } } } })));
  await send(me.email!, 'Cleer terms and policies', policiesEmailText(base));
  return { ok: true, email: me.email };
}
