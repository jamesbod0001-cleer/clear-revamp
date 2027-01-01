#!/usr/bin/env node
// Tells the browser, in the built index.html, about the files the web app fetches only once main.dart.js has run,
// so they download alongside it instead of after it.
//
// Without it, on a slow phone network (1.5 Mbps, 300 ms round trips, a phone 4 times slower than a laptop) the
// engine asks for FontManifest.json only once main.dart.js (~2 MB) has arrived and run, then the fonts it lists and
// Roboto (Flutter's default font, from fonts.gstatic.com), and after the first frame the backend settings
// (amplify_outputs, a deferred part of main.dart.js): round trips and downloads while the phone sits waiting.
// Everything named here is fetched at every start-up anyway: nothing extra is downloaded, it only starts sooner.
// Measured locally (HTTP/2, brotli, that network): first frame 26.0 s before, 24.3 s after, on average.
//
// What is preloaded is read from the build itself, never a guessed name:
//   - assets/FontManifest.json and every font in it (after scripts/trim-icon-fonts.py): the engine fetches these
//     with fetch(), so as="fetch" crossorigin, which is what fetch() asks for.
//   - Roboto: the engine's own address for it, found in main.dart.js. Skipped if it isn't there.
//   - the part files of the deferred libraries in STARTUP_LIBRARIES, from main.dart.js's own table of them.
//     Skipped (with a note) if a name isn't found exactly once.
// All are fetchpriority="low", behind the loading screen's logo, flutter_bootstrap.js and main.dart.js. Not
// preloaded: main.dart.js itself (measured: no faster, and the logo showed later), and CanvasKit (which of its
// builds the engine picks depends on the browser).
//
//   node scripts/web-preload.mjs apps/cleer_user/build/web
//
// Run after trim-icon-fonts.py (scripts/deploy-testing.sh does). Running it again replaces its own lines.
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

/** Deferred libraries loaded before the first real screen, by their import prefix. */
export const STARTUP_LIBRARIES = [
  'outputs', // apps/cleer_user/lib/config/amplify_setup.dart: `deferred as outputs`, loaded first thing in main()
];

const BEGIN = '<!-- BEGIN web-preload: written by scripts/web-preload.mjs -->';
const END = '<!-- END web-preload -->';
const BLOCK = /[ \t]*<!-- BEGIN web-preload[\s\S]*?<!-- END web-preload -->\n?/;
const DEFAULT_FALLBACK_BASE = 'https://fonts.gstatic.com/s/';

/** Roboto's address, as the engine in [mainJs] builds it, or null. */
export function robotoUrl(mainJs) {
  const path = mainJs.match(/"(roboto\/v\d+\/[A-Za-z0-9_-]+\.woff2)"/g);
  if (!path || path.length !== 1 || !mainJs.includes(`"${DEFAULT_FALLBACK_BASE}"`)) return null;
  return DEFAULT_FALLBACK_BASE + path[0].slice(1, -1);
}

/** The part files a deferred library needs, from dart2js's tables in [mainJs], or null when not exactly known. */
export function partsOf(mainJs, library) {
  const table = mainJs.match(/deferredLibraryParts:\{([^}]*)\}/g);
  const uris = mainJs.match(/deferredPartUris:\[([^\]]*)\]/g);
  if (table?.length !== 1 || uris?.length !== 1) return null;
  const esc = library.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const hits = [...table[0].matchAll(new RegExp(`[{,]"?${esc}"?:\\[([\\d,]*)\\]`, 'g'))];
  if (hits.length !== 1) return null;
  let names;
  try { names = JSON.parse(uris[0].slice('deferredPartUris:'.length)); } catch { return null; }
  const parts = hits[0][1] ? hits[0][1].split(',').map((i) => names[Number(i)]) : [];
  return parts.every((p) => typeof p === 'string' && /^[\w.-]+\.part\.js$/.test(p)) ? parts : null;
}

/** The files to preload, in the order the engine wants them. [notes] says what was skipped. */
export function preloads({ mainJs, fontManifest, exists = () => true, libraries = STARTUP_LIBRARIES }) {
  const links = [];
  const notes = [];
  for (const lib of libraries) {
    const parts = partsOf(mainJs, lib);
    if (!parts) notes.push(`deferred library "${lib}" not found exactly once in main.dart.js: not preloaded`);
    else for (const p of parts) (exists(p) ? links.push({ href: p, as: 'script', low: true }) : notes.push(`${p} missing`));
  }
  links.push({ href: 'assets/FontManifest.json', as: 'fetch', cors: true, low: true });
  for (const family of fontManifest) {
    for (const font of family.fonts) {
      const href = encodeURI(`assets/${font.asset}`);
      if (exists(`assets/${font.asset}`)) links.push({ href, as: 'fetch', cors: true, low: true });
      else notes.push(`${href} missing`);
    }
  }
  // The engine fetches Roboto only when the app bundles no font of that name.
  const roboto = fontManifest.some((f) => f.family === 'Roboto') ? null : robotoUrl(mainJs);
  if (roboto) links.push({ href: roboto, as: 'fetch', cors: true, low: true });
  else if (!fontManifest.some((f) => f.family === 'Roboto')) notes.push('Roboto address not found in main.dart.js: not preloaded');
  return { links, notes };
}

const attr = (s) => s.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;');

/** [html] with the preload lines in its <head> (replacing any from an earlier run). */
export function withPreloads(html, links) {
  const lines = links.map((l) => `  <link rel="preload" href="${attr(l.href)}" as="${l.as}"${l.cors ? ' crossorigin' : ''}${l.low ? ' fetchpriority="low"' : ''}>`);
  const block = [`  ${BEGIN}`, ...lines, `  ${END}`].join('\n') + '\n';
  const clean = html.replace(BLOCK, '');
  if (!/<\/head>/i.test(clean)) throw new Error('index.html has no </head>');
  return clean.replace(/<\/head>/i, `${block}</head>`);
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const dir = process.argv[2];
  if (!dir) { console.error('usage: node scripts/web-preload.mjs <build/web>'); process.exit(2); }
  const read = (f) => readFileSync(join(dir, f), 'utf8');
  const { links, notes } = preloads({
    mainJs: read('main.dart.js'),
    fontManifest: JSON.parse(read('assets/FontManifest.json')),
    exists: (f) => existsSync(join(dir, decodeURI(f))),
  });
  for (const n of notes) console.warn(`web-preload: ${n}`);
  writeFileSync(join(dir, 'index.html'), withPreloads(read('index.html'), links));
  console.log(`web-preload: ${links.length} files preloaded in ${join(dir, 'index.html')}`);
}
