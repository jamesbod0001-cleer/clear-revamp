import { cleerFromAddress } from '../shared/message-branding';
import { readFile, writeFile } from 'node:fs/promises';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { SESv2Client, SendEmailCommand } from '@aws-sdk/client-sesv2';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/monthly-statements';
import type { Schema } from '../../data/resource';
import { buildStatement, previousMonthLagos } from '../shared/statement';
import { statementPdf } from '../shared/statement-pdf';

const logger = new Logger({ serviceName: 'monthly-statements' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const ses = new SESv2Client({});
/** Rethink Sans static TTFs from FONT_REGULAR_URL / FONT_BOLD_URL, cached in /tmp per container. */
let fonts: { regular: Buffer; bold: Buffer } | null = null;
async function loadFont(url: string, file: string) {
  if (!url) throw new Error('FONT_URL_MISSING|Set FONT_REGULAR_URL and FONT_BOLD_URL to hosted Rethink Sans TTFs');
  try { return await readFile(`/tmp/${file}`); } catch { /* not cached */ }
  const res = await fetch(url, { signal: AbortSignal.timeout(15_000) }); // a hung font host must not hold the whole run
  if (!res.ok) throw new Error(`font ${res.status} ${url}`);
  const buf = Buffer.from(await res.arrayBuffer());
  await writeFile(`/tmp/${file}`, buf).catch(() => {});
  return buf;
}
const getFonts = async () => fonts ??= {
  regular: await loadFont(env.FONT_REGULAR_URL, 'rs-regular.ttf'),
  bold: await loadFont(env.FONT_BOLD_URL, 'rs-semibold.ttf'),
};
const BATCH = 40;                        // users per invocation (keeps well under the 15-min Lambda limit)
const ngn = (n: number) => '₦' + Math.round(Math.abs(n || 0)).toLocaleString('en-NG');

/**
 * v6 · F7 monthly statement email.
 * Schedule: 07:00 Lagos on the 1st (cron(0 6 1 * ? *) UTC) → { mode: 'run' }.
 *  - Pages through users with an email, statementEmail !== false, accountStatus not CLOSED.
 *  - One StatementEmail row per user+month (idempotent; reruns and retries never double-send).
 *  - Skips users with no activity that month (no empty emails).
 *  - Continues itself asynchronously with the next page token until all users are done.
 * Single send (from the app's "Email me this statement"): { mode: 'single', userId, month }.
 */
type Ev = { mode?: 'run' | 'single'; month?: string; nextToken?: string | null; userId?: string; force?: boolean };

export const handler = async (event: Ev = {}) => {
  const month = event.month && /^\d{4}-\d{2}$/.test(event.month) ? event.month : previousMonthLagos();
  if (event.mode === 'single') {
    if (!event.userId) return { ok: false, reason: 'NO_USER' };
    const { data: u } = await client.models.User.get({ id: event.userId });
    if (!u) return { ok: false, reason: 'NOT_FOUND' };
    return sendFor(u, month, true);
  }

  const { data: users, nextToken } = await client.models.User.list({
    filter: { email: { attributeExists: true }, accountStatus: { ne: 'CLOSED' } },
    limit: BATCH, nextToken: event.nextToken ?? undefined,
  });
  let sent = 0, skipped = 0, failed = 0;
  for (const u of users) {
    try {
      const r = await sendFor(u, month, !!event.force);
      r.ok ? sent++ : skipped++;
    } catch (e: any) {
      failed++;
      logger.error('statement email failed', { userId: u.id, month, e: e.message });
      await mark(u.id, month, 'FAILED', e.message?.slice(0, 300));
    }
  }
  logger.info('batch done', { month, sent, skipped, failed, more: !!nextToken });

  if (nextToken) {
    const { LambdaClient, InvokeCommand } = await import('@aws-sdk/client-lambda');
    await new LambdaClient({}).send(new InvokeCommand({
      FunctionName: process.env.AWS_LAMBDA_FUNCTION_NAME!, InvocationType: 'Event',
      Payload: Buffer.from(JSON.stringify({ mode: 'run', month, nextToken, force: event.force })),
    }));
  }
  return { month, sent, skipped, failed, more: !!nextToken };
};

async function sendFor(u: any, month: string, force: boolean): Promise<{ ok: boolean; reason?: string }> {
  if (!u.email) return { ok: false, reason: 'NO_EMAIL' };
  // Money records only go to an address the owner has confirmed.
  if (u.isEmailVerified !== true) return { ok: false, reason: 'EMAIL_NOT_VERIFIED' };
  if (!force && u.statementEmail === false) return { ok: false, reason: 'OPTED_OUT' };
  const id = `${u.id}#${month}`;
  const { data: prev } = await client.models.StatementEmail.get({ id });
  if (prev?.status === 'SENT' && !force) return { ok: false, reason: 'ALREADY_SENT' };

  const s = await buildStatement(client, u.id, month);
  if (!s.rows.length && !force) { await mark(u.id, month, 'SKIPPED_EMPTY'); return { ok: false, reason: 'EMPTY' }; }

  const monthLabel = new Date(`${month}-01T12:00:00Z`).toLocaleDateString('en-GB', { month: 'long', year: 'numeric', timeZone: 'UTC' });
  const holder = `${u.legalFirstName ?? u.firstName ?? ''} ${u.legalLastName ?? u.lastName ?? ''}`.trim() || 'Cleer account';
  const pdf = await statementPdf(s, { holder, monthLabel, fonts: await getFonts() });

  const first = (u.legalFirstName ?? u.firstName ?? 'there').split(' ')[0];
  const subject = `Your Cleer statement for ${monthLabel}`;
  const text = [
    `Hi ${first},`, '',
    `Your ${monthLabel} statement is attached.`, '',
    `Money in: ${ngn(s.moneyIn)}`, `Money out: ${ngn(s.moneyOut)}`, `Fees paid: ${ngn(s.fees)}`, `Transactions: ${s.rows.length}`, '',
    'You can also view and download it any time in the Cleer app: Profile → Statements & receipts.', '',
    'Didn’t expect this email? Turn off monthly statements in Profile → Statements & receipts.', '',
    '— Cleer',
  ].join('\n');
  const html = `<!doctype html><html><body style="margin:0;background:#F6F7F9;font-family:-apple-system,Segoe UI,Roboto,sans-serif;color:#1C211C">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:32px 16px">
<table role="presentation" width="560" cellpadding="0" cellspacing="0" style="max-width:560px;background:#fff;border:1px solid #E6E8EB;border-radius:16px">
<tr><td style="padding:28px 28px 8px"><div style="font-size:22px;font-weight:700;color:#030551">Cleer</div></td></tr>
<tr><td style="padding:8px 28px 0"><div style="font-size:20px;font-weight:600">Your ${monthLabel} statement</div>
<p style="font-size:14px;line-height:1.5;color:#424742;margin:8px 0 0">Hi ${escapeHtml(first)}, your statement is attached as a PDF.</p></td></tr>
<tr><td style="padding:20px 28px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr>
${[['Money in', s.moneyIn, '#005833'], ['Money out', s.moneyOut, '#1C211C'], ['Fees paid', s.fees, '#6D716D']].map(([l, v, c]) => `<td width="33%" style="padding:12px;border:1px solid #E6E8EB;border-radius:10px"><div style="font-size:11px;color:#6D716D">${l}</div><div style="font-size:16px;font-weight:600;color:${c}">${ngn(v as number)}</div></td>`).join('<td width="8"></td>')}
</tr></table></td></tr>
<tr><td style="padding:0 28px 24px;font-size:13px;line-height:1.5;color:#6D716D">View or download it any time in the app: Profile → Statements &amp; receipts.<br>Don’t want these? Turn off monthly statements in the same place.</td></tr>
</table></td></tr></table></body></html>`;

  const boundary = `cleer-${Date.now().toString(36)}`;
  const raw = [
    `From: ${cleerFromAddress(env.STATEMENT_FROM_EMAIL)}`, `To: ${u.email}`, `Subject: ${subject}`, 'MIME-Version: 1.0',
    `List-Unsubscribe: <mailto:${cleerFromAddress(env.STATEMENT_FROM_EMAIL)}?subject=unsubscribe-statements>`,
    `Content-Type: multipart/mixed; boundary="${boundary}"`, '',
    `--${boundary}`, `Content-Type: multipart/alternative; boundary="${boundary}-alt"`, '',
    `--${boundary}-alt`, 'Content-Type: text/plain; charset=UTF-8', 'Content-Transfer-Encoding: 8bit', '', text, '',
    `--${boundary}-alt`, 'Content-Type: text/html; charset=UTF-8', 'Content-Transfer-Encoding: 8bit', '', html, '',
    `--${boundary}-alt--`, '',
    `--${boundary}`, `Content-Type: application/pdf; name="cleer-statement-${month}.pdf"`, 'Content-Transfer-Encoding: base64',
    `Content-Disposition: attachment; filename="cleer-statement-${month}.pdf"`, '',
    pdf.toString('base64').replace(/.{76}/g, '$&\r\n'), '',
    `--${boundary}--`,
  ].join('\r\n');

  const r = await ses.send(new SendEmailCommand({
    FromEmailAddress: cleerFromAddress(env.STATEMENT_FROM_EMAIL),
    Destination: { ToAddresses: [u.email] },
    Content: { Raw: { Data: Buffer.from(raw) } },
    ConfigurationSetName: env.SES_CONFIGURATION_SET || undefined,
  }));
  await mark(u.id, month, 'SENT', undefined, r.MessageId, s.rows.length);
  return { ok: true };
}

async function mark(userId: string, month: string, status: string, error?: string, messageId?: string, rows?: number) {
  const id = `${userId}#${month}`, now = new Date().toISOString();
  const rec = { id, userId, month, status, error: error ?? null, messageId: messageId ?? null, rowCount: rows ?? null, updatedAt: now };
  const { data: prev } = await client.models.StatementEmail.get({ id });
  if (prev) await client.models.StatementEmail.update(rec as any);
  else await client.models.StatementEmail.create({ ...rec, createdAt: now } as any);
}

const escapeHtml = (s: string) => s.replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]!));
