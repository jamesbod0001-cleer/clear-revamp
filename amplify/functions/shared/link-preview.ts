// WA-Share: what a shared deal link (/a/<code>) shows in WhatsApp, SMS and other link previews.
//
// Owner decision (10 Dec 2026): a preview names only the first name of whoever made the deal and which way the money
// goes, never the amount, the item or anyone's full name. Anyone who sees the link sees it, so it shows no more than
// the link check (public-lookup verifyLink) already does. A deal that is closed, revoked, expired or unknown gets
// Cleer's general preview.

export const GENERAL_PREVIEW = {
  title: 'Cleer · held safely until delivery',
  description: 'Pay or get paid safely. The money is held safely until the item or job is delivered.',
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
  const name = firstNameOnly(creatorFirstName);
  if (!name) return GENERAL_PREVIEW;
  // The creator is the buyer (the sender) when they made it to pay; otherwise the seller asking to be paid.
  const creatorPays = agreement.initiatorId && agreement.initiatorId === agreement.senderId;
  return creatorPays
    ? { title: `${name} wants to pay you through Cleer`, description: 'Held safely until delivery. Open the link to see the deal and accept.' }
    : { title: `${name} asked you to pay through Cleer`, description: 'Your money is held safely until you have what you paid for. Open the link to see the deal.' };
}

const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

/**
 * The app's own page with the preview put in: its description, og:title and og:description are replaced (or added),
 * and nothing else changes, so the app still opens at the same address.
 */
export function withPreview(html: string, p: { title: string; description: string }): string {
  const tags = [
    `<meta name="description" content="${esc(p.description)}">`,
    `<meta property="og:site_name" content="Cleer">`,
    `<meta property="og:title" content="${esc(p.title)}">`,
    `<meta property="og:description" content="${esc(p.description)}">`,
    `<meta property="og:type" content="website">`,
  ].join('\n  ');
  const stripped = html
    .replace(/[ \t]*<meta\s+name="description"[^>]*>\s*/gi, '')
    .replace(/[ \t]*<meta\s+property="og:[a-z_:]+"[^>]*>\s*/gi, '');
  return /<head[^>]*>/i.test(stripped) ? stripped.replace(/<head[^>]*>/i, m => `${m}\n  ${tags}`) : stripped;
}

/**
 * The app's page when it can't be fetched: the same start-up and Content-Security-Policy tag the built index.html
 * has. The tag is written by `node scripts/web-csp.mjs --write`, which also checks it matches.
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
</head>
<body>
  <script src="/flutter_bootstrap.js" async></script>
</body>
</html>`;
