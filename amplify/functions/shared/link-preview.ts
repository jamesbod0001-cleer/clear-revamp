// WA-Share: what a shared deal link (/a/<code>) shows in WhatsApp, SMS and other link previews.
//
// The preview's words (og:title, og:description) name only the first name of whoever made the deal and which way the
// money goes (owner decision, 10 Dec 2026). A deal that is closed, revoked, expired or unknown gets Cleer's general
// preview.
//
// Owner decision (30 Dec 2026), replacing the 10 Dec rule for the picture: the preview may also show the amount and
// the item. The picture (shared/link-card.ts) is a business card with the maker's first name and
// last initial, the item, the amount and the link's code: what the deal's own page shows anyone signed out who opens
// an open link (preview-agreement). A link that page would not show in full (locked to a number, expired, revoked,
// accepted, closed, unknown, a rider's or a guest order's) gets Cleer's own card. The picture's address is the link's
// own with .png: no name or amount in it.
//
// Owner decision (30 Dec 2026): a bank-account deal (the buyer named the account the money goes to) shows nothing
// about the deal until the right account owner signs in. Its preview gets Cleer's own card and words that name nobody
// ("Someone wants to pay you through Cleer"): no name, amount or item, in the words or the picture.
//
// The loading screen (#cleer-splash in the app's index.html, shown for the half minute a slow phone takes to download
// the app) says only what the preview already says. When the link gets the deal's own card (linkCardFor: a signed-out
// visitor may see this deal in full), it shows og:title ("Peace wants to pay you through Cleer") and "Opening your
// deal…". Every other link (accepted, bank-account, locked, closed, unknown, a guest order) shows only "Opening
// Cleer…". Nothing about the deal beyond what og:title already says, ever.

import { creatorPays, LINK_CARD_VERSION, linkCardCode, linkCardFor, paysNamedAccount, renderLinkCard, type LinkCard, type LinkCardVariant } from './link-card';
import { publicFirstName } from './public-name';

export const GENERAL_PREVIEW = {
  title: 'Cleer · held safely until delivery',
  description: 'Pay or get paid safely. The money is held safely until the item or job is delivered.',
};

/** A bank-account deal: says someone wants to pay, and nothing that tells who, how much or for what. */
export const NAMED_ACCOUNT_PREVIEW = {
  title: 'Someone wants to pay you through Cleer',
  description: 'Held safely until delivery. Open the link and sign in to see if this deal is for you.',
};

const CLOSED = ['DRAFT', 'CANCELLED', 'REJECTED', 'RELEASED', 'PROCESSING_RELEASE'];

/** A shared deal's short code as it appears in /a/<code>: letters, digits and dashes. Null when it isn't one. */
export function linkCode(path: string): string | null {
  const m = /^\/a\/([A-Za-z0-9-]{4,20})\/?$/.exec(path);
  return m ? m[1].toUpperCase() : null;
}

/** Just the first word of a name, letters only, kept short. */
export function firstNameOnly(name: unknown): string | null {
  const first = String(name ?? '').trim().split(/\s+/)[0] ?? '';
  const clean = first.replace(/[^\p{L}'-]/gu, '').slice(0, 30);
  return clean.length >= 2 ? clean : null;
}

/** The preview for one deal, or the general one. [now] is for tests. */
export function dealPreview(agreement: any, creatorFirstName: unknown, now = Date.now()) {
  if (!agreement || agreement.linkRevokedAt || CLOSED.includes(agreement.status ?? '')) return GENERAL_PREVIEW;
  if (agreement.linkExpiresAt && Date.parse(agreement.linkExpiresAt) < now) return GENERAL_PREVIEW;
  if (paysNamedAccount(agreement)) return NAMED_ACCOUNT_PREVIEW;
  const name = firstNameOnly(creatorFirstName);
  if (!name) return GENERAL_PREVIEW;
  // The creator is the buyer (the sender) when they made it to pay; otherwise the seller asking to be paid. The card
  // (shared/link-card.ts) decides the same way, so its words and these always agree.
  return creatorPays(agreement)
    ? { title: `${name} wants to pay you through Cleer`, description: 'Held safely until delivery. Open the link to see the deal and accept.' }
    : { title: `${name} asked you to pay through Cleer`, description: 'Your money is held safely until you have what you paid for. Open the link to see the deal.' };
}

export type PreviewImage = { url: string; alt: string };
export const LINK_CARD_SIZE = { width: 1200, height: 628 };
export type CardBlank = LinkCardVariant | 'generic';
/** Where a blank card (drawn by scripts/wa-cards/link_card.py) is on the site. */
export const blankCardPath = (b: CardBlank) => `/link-card/${LINK_CARD_VERSION}-${b}.png`;
const GENERIC_ALT = 'Cleer: pay or get paid safely, held safely until delivery';

const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

/**
 * The app's own page with the preview put in: its description, og:title and og:description are replaced (or added),
 * and nothing else changes, so the app still opens at the same address.
 */
export function withPreview(html: string, p: { title: string; description: string }, image?: PreviewImage | null): string {
  const tags = [
    `<meta name="description" content="${esc(p.description)}">`,
    `<meta property="og:site_name" content="Cleer">`,
    `<meta property="og:title" content="${esc(p.title)}">`,
    `<meta property="og:description" content="${esc(p.description)}">`,
    `<meta property="og:type" content="website">`,
    ...(image ? [
      `<meta property="og:image" content="${esc(image.url)}">`,
      `<meta property="og:image:type" content="image/png">`,
      `<meta property="og:image:width" content="${LINK_CARD_SIZE.width}">`,
      `<meta property="og:image:height" content="${LINK_CARD_SIZE.height}">`,
      `<meta property="og:image:alt" content="${esc(image.alt)}">`,
      `<meta name="twitter:card" content="summary_large_image">`,
    ] : []),
  ].join('\n  ');
  const stripped = html
    .replace(/[ \t]*<meta\s+name="description"[^>]*>\s*/gi, '')
    .replace(/[ \t]*<meta\s+name="twitter:[a-z_:]+"[^>]*>\s*/gi, '')
    .replace(/[ \t]*<meta\s+property="og:[a-z_:]+"[^>]*>\s*/gi, '');
  return /<head[^>]*>/i.test(stripped) ? stripped.replace(/<head[^>]*>/i, m => `${m}\n  ${tags}`) : stripped;
}

/** What the loading screen says under the logo. [deal] only for a link that shows its deal in full (see the top). */
export function splashWords(p: { title: string }, deal: boolean): string {
  return deal
    ? `<p class="title">${esc(p.title)}</p><p class="line">Opening your deal…</p>`
    : '<p class="line">Opening Cleer…</p>';
}

const SPLASH_WORDS = /<div id="cleer-splash-words"[^>]*>[\s\S]*?<\/div>/i;

/** The page with [words] put in the loading screen. A page without one (an old index.html) is left as it is. */
export function withSplashWords(html: string, words: string): string {
  return html.replace(SPLASH_WORDS, () => `<div id="cleer-splash-words">${words}</div>`);
}

/**
 * The app's page when it can't be fetched: the same start-up, loading screen and Content-Security-Policy tag the
 * built index.html has. The tag is written by `node scripts/web-csp.mjs --write`, which also checks it matches; the
 * loading screen's style is index.html's (a test checks they match).
 */
export const FALLBACK_PAGE = `<!DOCTYPE html>
<html>
<head>
  <base href="/">
  <meta charset="UTF-8">
  <meta http-equiv="Content-Security-Policy" content="default-src 'self'; script-src 'self' 'wasm-unsafe-eval' https://www.gstatic.com https://browser.sentry-cdn.com; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob: https:; font-src 'self' data: https://fonts.gstatic.com; media-src 'self' data: blob:; connect-src 'self' blob: data: https://cognito-idp.eu-west-1.amazonaws.com https://cognito-identity.eu-west-1.amazonaws.com https://*.appsync-api.eu-west-1.amazonaws.com wss://*.appsync-realtime-api.eu-west-1.amazonaws.com https://*.s3.eu-west-1.amazonaws.com https://www.gstatic.com https://fonts.gstatic.com https://tiles.stadiamaps.com https://one.one.one.one https://ajax.googleapis.com wss://*.services.ai.azure.com https://*.ingest.sentry.io https://*.ingest.us.sentry.io https://*.ingest.de.sentry.io; worker-src 'self' blob:; frame-src 'self' blob:; object-src 'none'; base-uri 'self'; form-action 'self'">
  <title>Cleer</title>
  <link rel="icon" type="image/png" href="/favicon.png"/>
  <link rel="manifest" href="/manifest.json">
  <style>
    html, body { margin: 0; height: 100%; background: #030551; }
    #cleer-splash { position: fixed; inset: 0; display: flex; flex-direction: column; align-items: center; justify-content: center;
      gap: 20px; padding: 24px; box-sizing: border-box; text-align: center; color: #fff; font: 15px/1.4 system-ui, sans-serif;
      background: radial-gradient(120% 70% at 50% 38%, #0B1FA8 0%, #030551 58%, #02033A 100%); transition: opacity .25s ease-out; }
    #cleer-splash img { width: 104px; height: 104px; border-radius: 28px; box-shadow: 0 30px 60px -20px rgba(0,0,16,.7); }
    #cleer-splash p { margin: 0 auto; max-width: 320px; }
    #cleer-splash .title { font-size: 20px; font-weight: 600; line-height: 1.3; margin-bottom: 8px; }
    #cleer-splash .line { opacity: .8; }
    #cleer-splash .slow { display: none; font-size: 14px; opacity: .7; }
    #cleer-splash.slow .slow { display: block; }
    #cleer-splash.gone { opacity: 0; pointer-events: none; }
  </style>
</head>
<body>
  <div id="cleer-splash" role="status"><img src="/icons/Icon-192.png" alt="" fetchpriority="high"><div id="cleer-splash-words"></div><p class="slow">Still loading. This can take a minute on a slow connection.</p></div>
  <script src="/splash.js" defer></script>
  <script src="/flutter_bootstrap.js" async></script>
</body>
</html>`;

// ---- Serving ------------------------------------------------------------------------------------------------------

export type LinkDeps = {
  /** The site, as an https origin; '' gives no picture. */
  site: string;
  /** The app's index.html. */
  appPage: () => Promise<string>;
  /** The deal behind a code and its maker (a User), or null. May throw. */
  lookup: (code: string) => Promise<{ ag: any; creator: any } | null>;
  /** A blank card, or null when it can't be had. */
  blank: (b: CardBlank) => Promise<Buffer | null>;
};
export type LinkResponse = { statusCode: number; headers: Record<string, string>; body: string; isBase64Encoded?: boolean };

/** The words and the card for one code. Never throws: a problem gives the general preview and Cleer's own card. */
async function find(code: string, deps: LinkDeps): Promise<{ preview: { title: string; description: string }; card: LinkCard | null }> {
  try {
    const found = await deps.lookup(code);
    const ag = found?.ag;
    // A pay-code order is private to its buyer: no name in its preview.
    if (!ag || (ag.paymentLinkId && ag.acceptBy)) return { preview: GENERAL_PREVIEW, card: null };
    // A creator who has not been verified yet still carries the sign-up placeholder name: no name in the preview.
    return { preview: dealPreview(ag, publicFirstName(found.creator)), card: linkCardFor(ag, found.creator) };
  } catch (e) {
    console.warn('link preview lookup failed', String((e as Error)?.message ?? e).slice(0, 120));
    return { preview: GENERAL_PREVIEW, card: null };
  }
}

const quietly = (p: Promise<Buffer | null>) => p.catch(() => null);

/**
 * GET /a/<code>: the app's page with this deal's preview and picture, and its words on the loading screen. GET /a/<code>.png: that picture, drawn now
 * (WhatsApp fetches it when the link is shared). Neither ever fails: a problem gives the general preview, and Cleer's
 * own card (or, when even that can't be had, no picture).
 */
export async function serveLink(path: string, deps: LinkDeps): Promise<LinkResponse> {
  if (/^\/a\/[^/]*\.png$/.test(path)) return serveCard(linkCardCode(path), deps);
  const code = linkCode(path);
  const generic = quietly(deps.blank('generic'));
  const [html, found] = await Promise.all([deps.appPage(), code ? find(code, deps) : { preview: GENERAL_PREVIEW, card: null }]);
  let image: PreviewImage | null = null;
  if (/^https:\/\/[^/\s]+$/.test(deps.site)) {
    // The deal's own card only when its blank is there to draw on; the version makes WhatsApp fetch a redrawn card.
    if (found.card && await quietly(deps.blank(found.card.variant))) image = { url: `${deps.site}/a/${code}.png?v=${LINK_CARD_VERSION}`, alt: found.preview.title };
    else if (await generic) image = { url: `${deps.site}${blankCardPath('generic')}`, alt: GENERIC_ALT };
  }
  // The deal's words on the loading screen only where its own card is shown, and only its og:title.
  const deal = found.card != null && found.preview !== GENERAL_PREVIEW;
  return {
    statusCode: 200,
    headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'public, max-age=60', 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'strict-origin-when-cross-origin' },
    body: withSplashWords(withPreview(html, found.preview, image), splashWords(found.preview, deal)),
  };
}

/** A deal changes (accepted, paid, cancelled), so its card is kept ten minutes at most. */
const png = (body: Buffer): LinkResponse => ({
  statusCode: 200,
  isBase64Encoded: true,
  headers: { 'Content-Type': 'image/png', 'Cache-Control': 'public, max-age=600', 'X-Content-Type-Options': 'nosniff' },
  body: body.toString('base64'),
});

async function serveCard(code: string | null, deps: LinkDeps): Promise<LinkResponse> {
  const { card } = code ? await find(code, deps) : { card: null };
  if (card) {
    const blank = await quietly(deps.blank(card.variant));
    if (blank) {
      try { return png(renderLinkCard(blank, card)); } catch (e) { console.warn('link card not drawn', String((e as Error)?.message ?? e).slice(0, 120)); }
    }
  }
  const generic = await quietly(deps.blank('generic'));
  return generic ? png(generic) : { statusCode: 404, headers: { 'Cache-Control': 'no-store' }, body: '' };
}
