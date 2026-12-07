/** Nigerian SMS through Termii's DND route, which reaches lines that block promotional messages. */
export function termiiSmsReady(to: string, source: Record<string, string | undefined> = process.env) {
  return source.TERMII_SMS_ENABLED === 'true' && /^\+234[1-9]\d{9}$/.test(to);
}

export async function sendTermiiSms(to: string, text: string,
  source: Record<string, string | undefined> = process.env, request: typeof fetch = fetch) {
  let base: URL;
  try { base = new URL(source.TERMII_SMS_BASE_URL ?? ''); } catch { throw new Error('TERMII_SMS_NOT_READY'); }
  // The key travels in the body, so it only ever goes to a termii.com host.
  if (base.protocol !== 'https:' || !/^(?:[a-z0-9-]+\.)*termii\.com$/.test(base.hostname) || base.port ||
      base.username || base.password || base.search || base.hash || !/^\/?$/.test(base.pathname)) throw new Error('TERMII_SMS_NOT_READY');
  const key = source.TERMII_API_KEY?.trim(), from = source.TERMII_SMS_SENDER_ID || 'Cleer';
  if (!key || /\s/.test(key) || !/^[A-Za-z0-9 ]{3,11}$/.test(from)) throw new Error('TERMII_SMS_NOT_READY');
  if (!termiiSmsReady(to, source) || !text.trim() || text.length > 918) throw new Error('TERMII_SMS_INVALID');
  const response = await request(`${base.origin}/api/sms/send`, {
    method: 'POST', redirect: 'error', signal: AbortSignal.timeout(6000), headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ api_key: key, to: to.slice(1), from, sms: text, type: 'plain', channel: 'dnd' }),
  });
  if (!response.ok) throw new Error(`TERMII_SMS_REJECTED_${response.status}`);
  const result: any = await response.json().catch(() => null);
  const id = result?.message_id_str ?? result?.message_id;
  if ((result?.code && result.code !== 'ok') || (typeof id !== 'string' && typeof id !== 'number') || !String(id).trim()) {
    throw new Error('TERMII_SMS_UNCONFIRMED');
  }
  return { messageId: String(id) };
}
