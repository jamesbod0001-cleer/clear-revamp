#!/usr/bin/env node
// The web app's Content Security Policy, in one place.
//
// customHttp.yml (the response header on every file the host serves, for the customer and staff sites) and the
// <meta> tag in each app's web/index.html are written from POLICY below. The tag is a second copy for pages that
// reach the browser without the host's headers: shared deal links (/a/<code>) are drawn by the link-preview
// function from index.html (or, when it can't fetch that, from its FALLBACK_PAGE in
// amplify/functions/shared/link-preview.ts, which carries the same tag), and `flutter run -d chrome` serves no
// headers at all.
//
//   node scripts/web-csp.mjs           check the files match POLICY and POLICY keeps its limits (CI runs this)
//   node scripts/web-csp.mjs --write   write POLICY into customHttp.yml, both index.html files and the fallback page
//
// To add a site the app talks to: add it to POLICY, run --write, then deploy the web app and the hosting headers
// (scripts/deploy-testing.sh web, then hosting).
//
// ENFORCE = false is the way back if a release finds something missing and the fix can't wait for a deploy of the
// web app: the header becomes Content-Security-Policy-Report-Only (the browser console names what would be
// blocked, nothing is), and the page enforces BASELINE, the policy it enforced before December 2026, so nothing
// already shipped loses protection. Set it, run --write, deploy hosting (and web for the tag).
import { readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

export const ENFORCE = true;

const REGION = 'eu-west-1'; // testing and live both run here; a new region needs its hosts added below

/** Each directive with the reason for every source outside the app's own site. */
export const POLICY = {
  'default-src': ["'self'"],
  // CanvasKit, Flutter's drawing engine, is fetched from Google's CDN unless the build sets useLocalCanvasKit.
  // wasm-unsafe-eval lets it (and the selfie face finder in /face) compile WebAssembly; it does not allow eval().
  // Sentry's browser SDK is loaded by sentry_flutter only when a DSN is set. No inline script, no eval.
  'script-src': ["'self'", "'wasm-unsafe-eval'", 'https://www.gstatic.com', 'https://browser.sentry-cdn.com'],
  // Flutter's web engine writes <style> tags and style attributes as it draws: it cannot run without this.
  'style-src': ["'self'", "'unsafe-inline'"],
  // Ava's product finds show the shop's own photo, from whatever website or Instagram page sells it
  // (nearby_storefronts_screen.dart, WebHtmlElementStrategy.fallback), so pictures may come from any https site.
  // A picture cannot run code; everything else stays limited.
  'img-src': ["'self'", 'data:', 'blob:', 'https:'],
  // Flutter loads fonts by fetch (connect-src); this covers any stylesheet that names Google's font files.
  'font-src': ["'self'", 'data:', 'https://fonts.gstatic.com'],
  // Ava's voice clips play as data: MP3; recorded audio plays back from blob: URLs.
  'media-src': ["'self'", 'data:', 'blob:'],
  'connect-src': [
    "'self'",
    // Photos picked or taken in the browser are read back from blob: URLs; data: sends nothing anywhere.
    'blob:', 'data:',
    // Sign-in: Cognito user pool and identity pool (guest access to public files).
    `https://cognito-idp.${REGION}.amazonaws.com`, `https://cognito-identity.${REGION}.amazonaws.com`,
    // The app's API (AppSync), and its live updates over a WebSocket. The id differs per environment.
    `https://*.appsync-api.${REGION}.amazonaws.com`, `wss://*.appsync-realtime-api.${REGION}.amazonaws.com`,
    // Uploads and downloads, Amplify Storage and the server's presigned links (bucket.s3.<region>.amazonaws.com).
    `https://*.s3.${REGION}.amazonaws.com`,
    // CanvasKit's .wasm and the fallback fonts (emoji, other scripts) Flutter fetches when a glyph is missing.
    'https://www.gstatic.com', 'https://fonts.gstatic.com',
    // Map tiles (MAP_TILE_URL in scripts/deploy-testing.sh). A different tile server needs adding here.
    'https://tiles.stadiamaps.com',
    // The offline check pings these two (packages/cleer_api network_service_client.dart).
    'https://one.one.one.one', 'https://ajax.googleapis.com',
    // Talk to Ava: the browser's voice call goes straight to Azure AI Foundry (amplify/functions/shared/ava-call.ts).
    'wss://*.services.ai.azure.com',
    // Error reports, when a Sentry DSN is set. Sentry's ingest host is per region.
    'https://*.ingest.sentry.io', 'https://*.ingest.us.sentry.io', 'https://*.ingest.de.sentry.io',
  ],
  // Flutter's service worker (a stub that removes itself) and any worker a plugin starts from a blob.
  'worker-src': ["'self'", 'blob:'],
  // Printing on the web puts the PDF in a hidden blob: frame. Flutterwave's checkout opens in its own window.
  'frame-src': ["'self'", 'blob:'],
  'object-src': ["'none'"],
  'base-uri': ["'self'"],
  'form-action': ["'self'"],
  // Header only (a <meta> tag cannot set it). Same as X-Frame-Options: DENY.
  'frame-ancestors': ["'none'"],
};

/** What index.html enforced from 2026 until December 2026. Used only when ENFORCE is false. */
export const BASELINE =
  "default-src 'self'; script-src 'self' 'wasm-unsafe-eval' https://www.gstatic.com https://browser.sentry-cdn.com; " +
  "style-src 'self' 'unsafe-inline'; img-src 'self' data: blob: https:; font-src 'self' data: https://fonts.gstatic.com; " +
  "media-src 'self' data:; connect-src 'self' https: wss:; frame-src https: blob:; object-src 'none'; base-uri 'self'";

const HEADER_ONLY = new Set(['frame-ancestors', 'report-uri', 'report-to', 'sandbox']);
/** Directives that may name every https site, with the reason in POLICY. Nothing else may. */
const WIDE_ALLOWED = new Set(['img-src']);

export const render = (policy, { meta = false } = {}) =>
  Object.entries(policy)
    .filter(([name]) => !(meta && HEADER_ONLY.has(name)))
    .map(([name, sources]) => [name, ...sources].join(' '))
    .join('; ');

export function parse(text) {
  const out = {};
  for (const part of text.split(';')) {
    const [name, ...sources] = part.trim().split(/\s+/).filter(Boolean);
    if (name) out[name.toLowerCase()] = sources;
  }
  return out;
}

/** Why a policy no longer limits what it must. Empty when it is fine. */
export function weaknesses(text, { header = true } = {}) {
  const p = parse(text), out = [];
  for (const name of ['default-src', 'script-src', 'connect-src', 'object-src', 'base-uri', 'form-action', 'frame-src', 'worker-src']) {
    if (!p[name]) out.push(`${name} is missing`);
  }
  if (header && p['frame-ancestors']?.join(' ') !== "'none'") out.push("frame-ancestors must be 'none'");
  if (p['object-src'] && p['object-src'].join(' ') !== "'none'") out.push("object-src must be 'none'");
  for (const [name, sources] of Object.entries(p)) {
    for (const s of sources) {
      const v = s.toLowerCase();
      if (v === '*' || /^\*[:/]/.test(v)) out.push(`${name} allows every site (${s})`);
      else if (/^(https?|wss?):$/.test(v) && !(WIDE_ALLOWED.has(name) && v === 'https:')) out.push(`${name} allows every ${v} site`);
      else if (/^(http|ws):\/\//.test(v)) out.push(`${name} allows an unencrypted address (${s})`);
      else if (/^(https|wss):\/\/\*(\.[a-z]+)?$/.test(v) || /^(https|wss):\/\/\*\.(amazonaws\.com|on\.aws|azure\.com|sentry\.io|googleapis\.com)$/.test(v)) {
        out.push(`${name} wildcard is too broad (${s})`);
      }
    }
  }
  const script = (p['script-src'] ?? []).map((s) => s.toLowerCase());
  for (const bad of ["'unsafe-inline'", "'unsafe-eval'", 'data:', 'blob:', 'https:']) {
    if (script.includes(bad)) out.push(`script-src must not allow ${bad}`);
  }
  return out;
}

// ---- The files written from POLICY ----

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
export const FILES = {
  customHttp: 'customHttp.yml',
  // Files that carry the <meta> tag. The last is link-preview's fallback for shared deal links.
  pages: ['apps/cleer_user/web/index.html', 'apps/cleer_admin/web/index.html', 'amplify/functions/shared/link-preview.ts'],
};
const BEGIN = '      # BEGIN web-csp: written by scripts/web-csp.mjs --write. Edit the policy there, not here.';
const END = '      # END web-csp';
const BLOCK = new RegExp(`${BEGIN.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\n[\\s\\S]*?\\n${END}`);
const META = /<meta http-equiv="Content-Security-Policy" content="[^"]*">/;

export function headerBlock(enforce = ENFORCE) {
  const entry = (key, value) => `      - key: ${key}\n        value: "${value}"`;
  const lines = enforce
    ? [entry('Content-Security-Policy', render(POLICY))]
    : [entry('Content-Security-Policy-Report-Only', render(POLICY)), entry('Content-Security-Policy', `${BASELINE}; frame-ancestors 'none'`)];
  return [BEGIN, ...lines, END].join('\n');
}
export const metaTag = (enforce = ENFORCE) =>
  `<meta http-equiv="Content-Security-Policy" content="${enforce ? render(POLICY, { meta: true }) : BASELINE}">`;

/** Problems with the files as they stand. Empty when everything matches POLICY. */
export function check(read = (f) => readFileSync(join(root, f), 'utf8'), enforce = ENFORCE) {
  const out = weaknesses(render(POLICY)).map((w) => `POLICY: ${w}`);
  const yml = read(FILES.customHttp);
  const block = yml.match(BLOCK)?.[0];
  if (!block) out.push(`${FILES.customHttp}: the web-csp block is missing`);
  else if (block !== headerBlock(enforce)) out.push(`${FILES.customHttp}: the policy differs from scripts/web-csp.mjs (run it with --write)`);
  if ((yml.match(/key: Content-Security-Policy\b/g) ?? []).length !== (enforce ? 1 : 2)) {
    out.push(`${FILES.customHttp}: a Content-Security-Policy header is set outside the web-csp block`);
  }
  for (const page of FILES.pages) {
    const tags = read(page).match(new RegExp(META.source, 'g')) ?? [];
    if (tags.length !== 1) out.push(`${page}: expected one Content-Security-Policy tag, found ${tags.length}`);
    else if (tags[0] !== metaTag(enforce)) out.push(`${page}: the policy differs from scripts/web-csp.mjs (run it with --write)`);
  }
  // Every page the host serves gets the header, so none may carry inline script or inline event handlers.
  for (const page of servedPages()) {
    const html = read(page);
    if (/<script(?![^>]*\bsrc=)[^>]*>/i.test(html)) out.push(`${page}: inline <script> is blocked by script-src; move it to a .js file`);
    if (/<[a-z][^>]*\son[a-z]+\s*=/i.test(html)) out.push(`${page}: inline event handler (on...=) is blocked by script-src`);
  }
  return out;
}

/** The .html files under each app's web/ folder, which the host serves as they are. */
export function servedPages() {
  return ['apps/cleer_user/web', 'apps/cleer_admin/web'].flatMap((dir) =>
    readdirSync(join(root, dir), { recursive: true }).filter((f) => String(f).endsWith('.html')).map((f) => `${dir}/${f}`).sort());
}

export function write() {
  const yml = readFileSync(join(root, FILES.customHttp), 'utf8');
  if (!BLOCK.test(yml)) throw new Error(`${FILES.customHttp}: add the BEGIN/END web-csp lines first`);
  writeFileSync(join(root, FILES.customHttp), yml.replace(BLOCK, headerBlock()));
  for (const page of FILES.pages) {
    const html = readFileSync(join(root, page), 'utf8');
    if (!META.test(html)) throw new Error(`${page}: no Content-Security-Policy tag to replace`);
    writeFileSync(join(root, page), html.replace(META, metaTag()));
  }
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  if (process.argv.includes('--write')) write();
  const problems = check();
  if (!ENFORCE) console.warn('web-csp: REPORT-ONLY. The header only reports; the page enforces the older BASELINE.');
  for (const p of problems) console.error(`web-csp: ${p}`);
  if (problems.length) process.exit(1);
  console.log(`web-csp: ${ENFORCE ? 'enforced' : 'report-only'} policy matches in ${[FILES.customHttp, ...FILES.pages].join(', ')}`);
}
