import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { partsOf, preloads, robotoUrl, STARTUP_LIBRARIES, withPreloads } from './web-preload.mjs';

const read = (f) => readFileSync(new URL(`../${f}`, import.meta.url), 'utf8');

// The shapes dart2js and the web engine leave in main.dart.js (Flutter 3.41), cut down.
const MAIN_JS = [
  'r($,"fTs","f_i",()=>A.nH().gcxI()+"roboto/v32/KFOmCnqEu92Fr1Me4GZLCzYlKw.woff2")',
  'return s==null?"https://fonts.gstatic.com/s/":s}}',
  'deferredLibraryParts:{outputs:[0],app_localizations_en:[],app_localizations_ha:[1],seller_badge:[2,3],"pdf.1":[2,4]}',
  'deferredPartUris:["main.dart.js_1.part.js","main.dart.js_43.part.js","main.dart.js_20.part.js","main.dart.js_19.part.js","main.dart.js_7.part.js"]',
].join('\n');
const MANIFEST = [
  { family: 'MaterialIcons', fonts: [{ asset: 'fonts/MaterialIcons-Regular.otf' }] },
  { family: 'packages/cleer_ui/RethinkSans', fonts: [{ weight: 400, asset: 'packages/cleer_ui/assets/fonts/Rethink_Sans/RethinkSans-Regular.ttf' }, { weight: 700, asset: 'packages/cleer_ui/assets/fonts/Rethink_Sans/RethinkSans-Bold.ttf' }] },
];

test('the deferred parts of a library come from main.dart.js’s own table', () => {
  assert.deepEqual(partsOf(MAIN_JS, 'outputs'), ['main.dart.js_1.part.js']);
  assert.deepEqual(partsOf(MAIN_JS, 'seller_badge'), ['main.dart.js_20.part.js', 'main.dart.js_19.part.js']);
  assert.deepEqual(partsOf(MAIN_JS, 'pdf.1'), ['main.dart.js_20.part.js', 'main.dart.js_7.part.js']);
  assert.deepEqual(partsOf(MAIN_JS, 'app_localizations_en'), []);
  // Not there, or not certain: nothing.
  assert.equal(partsOf(MAIN_JS, 'pdf'), null);
  assert.equal(partsOf(MAIN_JS, 'missing'), null);
  assert.equal(partsOf('no tables here', 'outputs'), null);
  assert.equal(partsOf(MAIN_JS.replace('outputs:[0]', 'outputs:[9]'), 'outputs'), null);
  assert.equal(partsOf(MAIN_JS + '\n' + MAIN_JS, 'outputs'), null);
});

test('Roboto’s address is the engine’s own, and only when the engine uses Google’s default', () => {
  assert.equal(robotoUrl(MAIN_JS), 'https://fonts.gstatic.com/s/roboto/v32/KFOmCnqEu92Fr1Me4GZLCzYlKw.woff2');
  assert.equal(robotoUrl(MAIN_JS.replace('https://fonts.gstatic.com/s/', 'https://example.com/')), null);
  assert.equal(robotoUrl('nothing'), null);
});

test('preloads: the start-up parts, the font list, every font in it and Roboto, all at low priority', () => {
  const { links, notes } = preloads({ mainJs: MAIN_JS, fontManifest: MANIFEST });
  assert.deepEqual(notes, []);
  assert.deepEqual(links, [
    { href: 'main.dart.js_1.part.js', as: 'script', low: true },
    { href: 'assets/FontManifest.json', as: 'fetch', cors: true, low: true },
    { href: 'assets/fonts/MaterialIcons-Regular.otf', as: 'fetch', cors: true, low: true },
    { href: 'assets/packages/cleer_ui/assets/fonts/Rethink_Sans/RethinkSans-Regular.ttf', as: 'fetch', cors: true, low: true },
    { href: 'assets/packages/cleer_ui/assets/fonts/Rethink_Sans/RethinkSans-Bold.ttf', as: 'fetch', cors: true, low: true },
    { href: 'https://fonts.gstatic.com/s/roboto/v32/KFOmCnqEu92Fr1Me4GZLCzYlKw.woff2', as: 'fetch', cors: true, low: true },
  ]);
  // A file the build doesn't have, a library that isn't there, or a bundled Roboto: left out, with a note.
  const missing = preloads({ mainJs: MAIN_JS, fontManifest: MANIFEST, exists: (f) => !f.includes('Bold'), libraries: ['outputs', 'nope'] });
  assert.ok(!missing.links.some((l) => l.href.includes('Bold')));
  assert.match(missing.notes.join('\n'), /"nope" not found[\s\S]*RethinkSans-Bold\.ttf missing/);
  const bundled = preloads({ mainJs: MAIN_JS, fontManifest: [...MANIFEST, { family: 'Roboto', fonts: [] }] });
  assert.ok(!bundled.links.some((l) => l.href.includes('gstatic')));
});

test('the preload lines go in the head once, after <base>, and a second run replaces them', () => {
  const page = read('apps/cleer_user/web/index.html');
  const { links } = preloads({ mainJs: MAIN_JS, fontManifest: MANIFEST });
  const once = withPreloads(page, links);
  const twice = withPreloads(once, links);
  assert.equal(twice, once);
  assert.equal((once.match(/rel="preload"/g) ?? []).length, links.length);
  assert.ok(once.indexOf('<base href') < once.indexOf('rel="preload"'));
  assert.ok(once.indexOf('rel="preload"') < once.indexOf('</head>'));
  assert.doesNotMatch(once, /href="main\.dart\.js"/);
  assert.match(once, /<link rel="preload" href="assets\/FontManifest\.json" as="fetch" crossorigin fetchpriority="low">/);
  assert.match(once, /<link rel="preload" href="main\.dart\.js_1\.part\.js" as="script" fetchpriority="low">/);
  // Only the block is added.
  assert.equal(once.replace(/[ \t]*<!-- BEGIN web-preload[\s\S]*?<!-- END web-preload -->\n/, ''), page);
  assert.throws(() => withPreloads('<html></html>', links), /no <\/head>/);
});

test('the deploy trims the icon fonts, then writes the preloads', () => {
  const deploy = read('scripts/deploy-testing.sh');
  // CanvasKit stays on Google's CDN: this host compresses its .wasm to 2.13 MB, Google to 1.63 MB.
  assert.doesNotMatch(deploy.match(/flutter build web [^\n]*/)[0], /--no-web-resources-cdn/);
  const trim = deploy.indexOf('scripts/trim-icon-fonts.py apps/cleer_user/build/web');
  const preload = deploy.indexOf('node scripts/web-preload.mjs apps/cleer_user/build/web');
  assert.ok(trim > 0 && preload > trim, 'web-preload runs after trim-icon-fonts');
  assert.ok(preload < deploy.indexOf('zip -qr'), 'and before the upload');
  // The start-up library is still loaded by that name.
  assert.deepEqual(STARTUP_LIBRARIES, ['outputs']);
  assert.match(read('apps/cleer_user/lib/config/amplify_setup.dart'), /deferred as outputs;/);
});
