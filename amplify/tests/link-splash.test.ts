// The loading screen of a shared deal link (/a/<code>): what it says while a slow phone downloads the app.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { FALLBACK_PAGE, serveLink, splashWords, withSplashWords, type LinkDeps } from '../functions/shared/link-preview';

const INDEX = readFileSync(new URL('../../apps/cleer_user/web/index.html', import.meta.url), 'utf8');
const SPLASH_JS = readFileSync(new URL('../../apps/cleer_user/web/splash.js', import.meta.url), 'utf8');

// An open deal, as a signed-out visitor sees it in full (the same as link-card.test.ts).
const open = {
  id: 'a1', shortCode: 'C2SF-2LCN-2BJ4', status: 'AWAITING_RECIPIENT', initiatorRole: 'SENDER', initiatorId: 'peace', senderId: 'peace',
  amount: 5000, currency: 'NGN', description: 'massage', linkLocked: true, invitedPhone: null,
  linkExpiresAt: new Date(Date.now() + 86_400_000).toISOString(),
};
const peace = { id: 'peace', firstName: 'Peace', lastName: 'Okafor', accountStatus: 'ACTIVE' };

const deps = (ag: any, over: Partial<LinkDeps> = {}): LinkDeps => ({
  site: 'https://testing.cleerpayments.com',
  appPage: async () => INDEX,
  lookup: async (code) => (ag && code === ag.shortCode ? { ag, creator: peace } : null),
  blank: async () => null,
  ...over,
});
/** The words in the loading screen, tags taken out. */
const words = (html: string) => {
  const m = html.match(/<div id="cleer-splash-words">([\s\S]*?)<\/div>/);
  assert.ok(m, 'the loading screen has its words');
  return m![1].replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
};
const meta = (html: string, prop: string) => html.match(new RegExp(`<meta (?:property|name)="${prop}" content="([^"]*)">`))?.[1] ?? null;

test('splash: a link that shows its deal in full says the preview’s title and that the deal is opening', async () => {
  const r = await serveLink('/a/c2sf-2lcn-2bj4', deps(open));
  assert.equal(words(r.body), 'Peace wants to pay you through Cleer Opening your deal…');
  // Exactly the words of og:title, nothing more: no amount, item or surname.
  assert.equal(meta(r.body, 'og:title'), 'Peace wants to pay you through Cleer');
  assert.doesNotMatch(words(r.body), /5,?000|₦|massage|Okafor/);
  // Still inside #cleer-splash, which splash.js removes on the app's first frame.
  assert.match(r.body, /<div id="cleer-splash" [^>]*><img [^>]*><div id="cleer-splash-words"><p class="title">/);
  // A seller's request reads the same way.
  const seller = { ...open, initiatorRole: 'RECIPIENT', senderId: null, recipientId: 'peace' };
  const s = await serveLink('/a/C2SF-2LCN-2BJ4', deps(seller));
  assert.equal(words(s.body), `${meta(s.body, 'og:title')} Opening your deal…`);
});

test('splash: every link that shows nothing of its deal says only “Opening Cleer…”', async () => {
  for (const [why, ag, path] of [
    ['locked', { ...open, invitedPhone: '+2348000000000' }, '/a/C2SF-2LCN-2BJ4'],
    ['expired', { ...open, linkExpiresAt: '2026-01-01T00:00:00Z' }, '/a/C2SF-2LCN-2BJ4'],
    ['accepted', { ...open, acceptedAt: '2026-12-29T00:00:00Z', status: 'FUNDED' }, '/a/C2SF-2LCN-2BJ4'],
    ['closed', { ...open, status: 'CANCELLED' }, '/a/C2SF-2LCN-2BJ4'],
    ['bank account', { ...open, payoutLocked: true }, '/a/C2SF-2LCN-2BJ4'],
    ['guest order', { ...open, paymentLinkId: 'p', acceptBy: '2027-01-01T00:00:00Z' }, '/a/C2SF-2LCN-2BJ4'],
    ['unknown', null, '/a/ZZZZ-ZZZZ'],
    ['not a code', null, '/a/x'],
  ] as const) {
    const r = await serveLink(path, deps(ag));
    assert.equal(words(r.body), 'Opening Cleer…', why);
  }
  // A lookup that fails, too.
  const r = await serveLink('/a/C2SF-2LCN-2BJ4', deps(open, { lookup: async () => { throw new Error('db'); } }));
  assert.equal(words(r.body), 'Opening Cleer…');
});

test('splash: the words are HTML-escaped and never break out of the loading screen', () => {
  const html = splashWords({ title: '<script>alert(1)</script> & "x"' }, true);
  assert.doesNotMatch(html, /<script|"x"/);
  assert.match(html, /&lt;script&gt;alert\(1\)&lt;\/script&gt; &amp; &quot;x&quot;/);
  // Replacement patterns in the words are kept as written.
  const out = withSplashWords(INDEX, splashWords({ title: 'A $& $1 $` b' }, true));
  assert.match(out, /<p class="title">A \$&amp; \$1 \$` b<\/p>/);
  // Only the one loading screen is touched; a page without one is left as it is.
  assert.equal((out.match(/id="cleer-splash-words"/g) ?? []).length, 1);
  const plain = '<html><body></body></html>';
  assert.equal(withSplashWords(plain, splashWords({ title: 't' }, true)), plain);
});

test('splash: the fallback page has the same loading screen as index.html and still starts the app', async () => {
  const style = (html: string) => html.match(/<style>[\s\S]*?<\/style>/)?.[0].replace(/\s+/g, ' ');
  assert.ok(style(INDEX));
  assert.equal(style(FALLBACK_PAGE), style(INDEX));
  const r = await serveLink('/a/C2SF-2LCN-2BJ4', deps(open, { appPage: async () => FALLBACK_PAGE }));
  assert.equal(words(r.body), 'Peace wants to pay you through Cleer Opening your deal…');
  assert.match(r.body, /<script src="\/splash\.js" defer><\/script>\s*<script src="\/flutter_bootstrap\.js" async><\/script>/);
  // No inline script: the Content-Security-Policy allows none.
  assert.doesNotMatch(FALLBACK_PAGE + INDEX, /<script(?![^>]*\bsrc=)[^>]*>/);
});

test('splash: after 8 seconds without the app, every page says it is still loading; nothing says who holds the money', () => {
  assert.match(INDEX, /<p class="slow">Still loading\. This can take a minute on a slow connection\.<\/p>/);
  assert.match(INDEX, /#cleer-splash \.slow \{ display: none;/);
  assert.match(INDEX, /#cleer-splash\.slow \.slow \{ display: block; \}/);
  assert.match(SPLASH_JS, /classList\.add\('slow'\)[\s\S]*8000/);
  assert.match(SPLASH_JS, /clearTimeout\(slow\)/);
  const screen = (html: string) => html.match(/<div id="cleer-splash"[\s\S]*?<\/p><\/div>/)![0];
  for (const html of [INDEX, FALLBACK_PAGE, splashWords({ title: 'Peace wants to pay you through Cleer' }, true), splashWords({ title: '' }, false)]) {
    assert.doesNotMatch(html.includes('cleer-splash"') ? screen(html) : html, /holds? (the|your) money/i);
  }
  // No request to another site from the loading screen: the logo is the site's own.
  assert.doesNotMatch(screen(INDEX) + screen(FALLBACK_PAGE), /https?:/);
});
