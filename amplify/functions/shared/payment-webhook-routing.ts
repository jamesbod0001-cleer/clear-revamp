import { createHmac, timingSafeEqual } from 'node:crypto';
type Event = { headers?: Record<string, string | undefined>; body?: string | null; isBase64Encoded?: boolean; requestContext?: { http?: { method?: string } } };
type Config = { secret?: string; mainUrl?: string; testingUrl?: string };
/** A copied or previously saved main URL must never opt testing into main delivery. */
export function paymentWebhookConfig(source: Record<string, string | undefined> = process.env): Config {
  return {
    secret: source.FLW_SECRET_HASH,
    testingUrl: source.TESTING_WEBHOOK_URL,
    mainUrl: source.FLW_SHARED_WEBHOOK_ENABLED === 'true' ? source.MAIN_WEBHOOK_URL : undefined,
  };
}
const validTarget = (url: string) => {
  try { const u = new URL(url); return u.protocol === 'https:' && u.hostname.endsWith('.lambda-url.eu-west-1.on.aws') && !u.username && !u.password && !u.search && u.pathname === '/'; }
  catch { return false; }
};
/** Keep the raw body and provider signature intact. Each existing backend owns its record lookups.
 * A failure at either destination asks Flutterwave to retry; successful deliveries remain idempotent.
 */
export async function routePaymentWebhook(event: Event, config: Config, send: typeof fetch = fetch) {
  if (event.requestContext?.http?.method && event.requestContext.http.method !== 'POST') return { statusCode: 405, body: 'POST required' };
  const raw = event.isBase64Encoded ? Buffer.from(event.body ?? '', 'base64').toString('utf8') : event.body ?? '';
  if (Buffer.byteLength(raw) > 1_000_000) return { statusCode: 413, body: 'Payload too large' };
  const headers = Object.fromEntries(Object.entries(event.headers ?? {}).map(([k, v]) => [k.toLowerCase(), v]));
  const signature = headers['flutterwave-signature'];
  if (!config.secret || !signature || !raw) return { statusCode: 401, body: 'Invalid signature' };
  const actual = Buffer.from(signature), expected = Buffer.from(createHmac('sha256', config.secret).update(raw).digest('base64'));
  if (actual.length !== expected.length || !timingSafeEqual(actual, expected)) return { statusCode: 401, body: 'Invalid signature' };
  try { const payload = JSON.parse(raw); if (!payload || typeof payload !== 'object' || typeof (payload.type ?? payload.event) !== 'string') return { statusCode: 400, body: 'Invalid event' }; }
  catch { return { statusCode: 400, body: 'Invalid JSON' }; }
  const targets = [...new Set([config.mainUrl, config.testingUrl].filter((v): v is string => !!v))];
  if (!targets.length || targets.some(url => !validTarget(url))) return { statusCode: 503, body: 'Webhook routing unavailable' };
  const deliveries = await Promise.allSettled(targets.map(url => send(url, {
    method: 'POST', body: raw, headers: { 'Content-Type': 'application/json', 'flutterwave-signature': signature },
    signal: AbortSignal.timeout(20_000), redirect: 'error',
  })));
  const failed = deliveries.some(result => result.status === 'rejected' || result.value.status !== 200);
  return { statusCode: failed ? 503 : 200, body: failed ? 'Retry required' : 'Webhook received' };
}
