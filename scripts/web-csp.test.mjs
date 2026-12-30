import test from 'node:test';
import assert from 'node:assert/strict';
import { BASELINE, check, ENFORCE, FILES, POLICY, headerBlock, metaTag, parse, render, weaknesses } from './web-csp.mjs';

test('the header, both index.html tags and the served pages match scripts/web-csp.mjs', () => {
  assert.deepEqual(check(), []);
});

test('the web app enforces the policy (switching to report-only is a deliberate change to this test too)', () => {
  assert.equal(ENFORCE, true);
});

test('the policy keeps its limits on scripts, connections and framing', () => {
  const p = parse(render(POLICY));
  assert.deepEqual(weaknesses(render(POLICY)), []);
  assert.deepEqual(p['frame-ancestors'], ["'none'"]);
  assert.deepEqual(p['object-src'], ["'none'"]);
  for (const s of p['script-src']) assert.match(s, /^('self'|'wasm-unsafe-eval'|https:\/\/[a-z0-9.-]+)$/);
  for (const s of p['connect-src']) assert.match(s, /^('self'|blob:|data:|(https|wss):\/\/(\*\.)?[a-z0-9.-]+\.[a-z]+)$/);
});

test('the guard rejects a policy that stops limiting scripts or connections', () => {
  const good = render(POLICY);
  const swap = (name, value) => render({ ...POLICY, [name]: value });
  assert.match(weaknesses(swap('connect-src', ['*'])).join(), /connect-src allows every site/);
  assert.match(weaknesses(swap('connect-src', ["'self'", 'https:', 'wss:'])).join(), /every https: site.*every wss: site/);
  assert.match(weaknesses(swap('connect-src', ["'self'", 'https://*.amazonaws.com'])).join(), /too broad/);
  assert.match(weaknesses(swap('connect-src', ["'self'", 'http://example.com'])).join(), /unencrypted/);
  assert.match(weaknesses(swap('script-src', ["'self'", "'unsafe-inline'"])).join(), /unsafe-inline/);
  assert.match(weaknesses(swap('script-src', ["'self'", "'unsafe-eval'"])).join(), /unsafe-eval/);
  assert.match(weaknesses(swap('script-src', ["'self'", 'https:'])).join(), /every https: site/);
  assert.match(weaknesses(swap('frame-src', ['*'])).join(), /frame-src allows every site/);
  assert.match(weaknesses(swap('frame-ancestors', ['https://example.com'])).join(), /frame-ancestors must be 'none'/);
  assert.match(weaknesses(good.replace(/script-src [^;]*; /, '')).join(), /script-src is missing/);
  assert.match(weaknesses(good.replace(/connect-src [^;]*; /, '')).join(), /connect-src is missing/);
  assert.match(weaknesses(good.replace(/form-action [^;]*; /, '')).join(), /form-action is missing/);
  // Only pictures may come from any https site.
  assert.deepEqual(weaknesses(swap('img-src', ["'self'", 'https:'])), []);
});

test('the guard catches files edited by hand, a second header, and inline script on a served page', () => {
  const yml = `customHeaders:\n  - pattern: '**/*'\n    headers:\n${headerBlock()}\n`;
  const page = `<head>${metaTag()}</head><body><script src="flutter_bootstrap.js" async></script></body>`;
  const files = (over = {}) => (f) => over[f] ?? (f.endsWith('.yml') ? yml : page);
  assert.deepEqual(check(files({ 'apps/cleer_user/web/close_payment.html': '<p>' })), []);
  assert.match(check(files({ 'customHttp.yml': yml.replace("'none'\"", "https://x.example\"") })).join(), /customHttp.yml: the policy differs/);
  assert.match(check(files({ 'customHttp.yml': `${yml}      - key: Content-Security-Policy\n        value: "default-src *"\n` })).join(), /outside the web-csp block/);
  assert.match(check(files({ 'apps/cleer_user/web/index.html': page.replace("connect-src 'self'", 'connect-src *') })).join(), /index.html: the policy differs/);
  assert.match(check(files({ 'apps/cleer_user/web/close_payment.html': '<script>alert(1)</script>' })).join(), /close_payment.html: inline <script>/);
  assert.match(check(files({ 'apps/cleer_user/web/sms/terms.html': '<a onclick="x()">' })).join(), /inline event handler/);
});

test('report-only mode keeps the previous policy enforced and reports the new one', () => {
  const block = headerBlock(false);
  assert.match(block, /key: Content-Security-Policy-Report-Only\n        value: "default-src 'self'; script-src/);
  assert.match(block, new RegExp(`key: Content-Security-Policy\\n        value: "${BASELINE.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}; frame-ancestors 'none'"`));
  assert.equal(metaTag(false), `<meta http-equiv="Content-Security-Policy" content="${BASELINE}">`);
  // The baseline itself still limits scripts.
  assert.deepEqual(weaknesses(BASELINE, { header: false }).filter((w) => w.startsWith('script-src')), []);
});

test('the shared-link fallback page carries the same tag, and the check catches it going missing or stale', () => {
  // link-preview serves /a/<code> from this page when it can't fetch index.html; it sends no policy header itself.
  const fallback = 'amplify/functions/shared/link-preview.ts';
  assert.ok(FILES.pages.includes(fallback));
  const yml = `customHttp:\n${headerBlock()}\n`;
  const page = `<head>${metaTag()}</head><body><script src="flutter_bootstrap.js" async></script></body>`;
  const files = (over = {}) => (f) => over[f] ?? (f.endsWith('.yml') ? yml : page);
  assert.deepEqual(check(files()), []);
  assert.match(check(files({ [fallback]: 'export const FALLBACK_PAGE = `<head></head>`;' })).join(), /link-preview.ts: expected one Content-Security-Policy tag, found 0/);
  assert.match(check(files({ [fallback]: page.replace("object-src 'none'", 'object-src *') })).join(), /link-preview.ts: the policy differs/);
});
