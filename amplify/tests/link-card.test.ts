import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { decodePng } from '../functions/shared/png';
import {
  cardText, creatorPays, drawLinkCard, LINK_CARD_VERSION, linkCardCode, linkCardFor, nameless, renderLinkCard, type LinkCard,
} from '../functions/shared/link-card';
import { LINK_CARD_GLYPHS } from '../functions/shared/link-card-glyphs';
import { blankCardPath, GENERAL_PREVIEW, serveLink, type CardBlank, type LinkDeps } from '../functions/shared/link-preview';

const blank = (b: CardBlank) => readFileSync(new URL(`../../apps/cleer_user/web${blankCardPath(b)}`, import.meta.url));
const PAGE = '<!DOCTYPE html><html><head><meta property="og:title" content="old"><meta name="twitter:card" content="summary"></head><body></body></html>';
const NOW = Date.parse('2026-12-30T12:00:00Z');

// An open deal, as a signed-out visitor sees it in full: no invited number, not accepted, not expired.
const open = {
  id: 'a1', shortCode: 'C2SF-2LCN-2BJ4', status: 'AWAITING_RECIPIENT', initiatorRole: 'SENDER', initiatorId: 'peace', senderId: 'peace',
  amount: 5000, currency: 'NGN', description: 'massage', linkLocked: true, invitedPhone: null,
};
const peace = { id: 'peace', firstName: 'Peace', lastName: 'Okafor', accountStatus: 'ACTIVE' };
const PEACE: LinkCard = { variant: 'sender', name: 'Peace O.', item: 'massage', amount: 5000, code: 'C2SF-2LCN-2BJ4' };

/** Pixels that differ from the blank card, inside and outside a box. */
function changed(a: Buffer, b: Buffer, box: [number, number, number, number]) {
  const x = decodePng(a), y = decodePng(b);
  let inside = 0, outside = 0;
  for (let py = 0; py < x.height; py++) for (let px = 0; px < x.width; px++) {
    const o = (py * x.width + px) * 3;
    if (x.data[o] === y.data[o] && x.data[o + 1] === y.data[o + 1] && x.data[o + 2] === y.data[o + 2]) continue;
    if (px >= box[0] && px <= box[2] && py >= box[1] && py <= box[3]) inside++; else outside++;
  }
  return { inside, outside };
}

// ---- What a card shows ----------------------------------------------------------------------------------------------

test('link card: an open deal shows the maker’s first name and initial, the item, the amount and the code', () => {
  assert.deepEqual(linkCardFor(open, peace, NOW), PEACE);
  // A seller asking to be paid gets the other card.
  assert.equal(linkCardFor({ ...open, initiatorRole: 'RECIPIENT', senderId: null }, peace, NOW)?.variant, 'recipient');
  // The words follow the og:title's: the maker pays when they are the sender.
  assert.equal(creatorPays({ initiatorRole: 'SENDER' }), true);
  assert.equal(creatorPays({ initiatorRole: 'RECIPIENT', initiatorId: 'x', senderId: 'x' }), false);
  assert.equal(creatorPays({ initiatorId: 'x', senderId: 'x' }), true);
  // A maker still named "Pending" has no name on the card; an unlocked link with an invited number is open.
  assert.equal(linkCardFor(open, { ...peace, firstName: 'Pending' }, NOW)?.name, null);
  assert.equal(linkCardFor({ ...open, invitedPhone: '+2348000000000', linkLocked: false }, peace, NOW)?.name, 'Peace O.');
  assert.ok(linkCardFor({ ...open, status: 'AWAITING_FUNDING', linkExpiresAt: '2026-12-31T00:00:00Z' }, peace, NOW));
});

test('link card privacy: anything the deal’s page would not show a signed-out visitor in full gets Cleer’s own card', () => {
  for (const [why, ag, who] of [
    ['unknown', null, peace],
    ['no code', { ...open, shortCode: '' }, peace],
    ['locked to a number', { ...open, invitedPhone: '+2348000000000' }, peace],
    ['locked to a number (lock unset)', { ...open, invitedPhone: '+2348000000000', linkLocked: null }, peace],
    ['expired', { ...open, linkExpiresAt: '2026-12-29T00:00:00Z' }, peace],
    ['unreadable expiry', { ...open, linkExpiresAt: 'soon' }, peace],
    ['revoked', { ...open, linkRevokedAt: '2026-12-29T00:00:00Z' }, peace],
    ['accepted', { ...open, acceptedAt: '2026-12-29T00:00:00Z' }, peace],
    ['funded', { ...open, status: 'FUNDED' }, peace],
    ['released', { ...open, status: 'RELEASED' }, peace],
    ['cancelled', { ...open, status: 'CANCELLED' }, peace],
    ['draft', { ...open, status: 'DRAFT' }, peace],
    ['rider pay at the door', { ...open, activeShipmentId: 'ship1' }, peace],
    ['guest order', { ...open, paymentLinkId: 'pl1', acceptBy: '2026-12-31T00:00:00Z' }, peace],
    ['other currency', { ...open, currency: 'USD' }, peace],
    ['no amount', { ...open, amount: 0 }, peace],
    ['too large', { ...open, amount: 1e13 }, peace],
    ['frozen maker', open, { ...peace, accountStatus: 'FROZEN' }],
    ['pays into a bank account the buyer named', { ...open, payoutLocked: true }, peace],
  ] as const) assert.equal(linkCardFor(ag, who, NOW), null, why);
});

// ---- Drawing --------------------------------------------------------------------------------------------------------

test('link card render: a 1200×628 PNG with the parts drawn in their places and nothing else touched', () => {
  const out = renderLinkCard(blank('sender'), PEACE);
  const img = decodePng(out);
  assert.deepEqual([img.width, img.height], [1200, 628]);
  // Everything drawn lies in the card's text column (name to amount) or the code's place in the footer.
  const { inside, outside } = changed(out, blank('sender'), [370, 140, 1080, 430]);
  const code = changed(out, blank('sender'), [880, 490, 1080, 530]);
  assert.ok(inside > 8000, `drawn: ${inside}`);
  assert.equal(outside - code.inside, 0);
  assert.ok(code.inside > 300, `code: ${code.inside}`);
  // The name is navy: some pixel of "Peace O." is exactly the name's colour.
  const navy = LINK_CARD_GLYPHS.name.color;
  let found = false;
  for (let y = 150; y < 230 && !found; y++) for (let x = 380; x < 700; x++) {
    const o = (y * 1200 + x) * 3;
    if (img.data[o] === navy[0] && img.data[o + 1] === navy[1] && img.data[o + 2] === navy[2]) { found = true; break; }
  }
  assert.ok(found);
});

test('link card render: a long name shrinks, then is cut with …; a long item is cut with …; the amount never is', () => {
  const { name: N, item: I } = LINK_CARD_GLYPHS;
  // Right edge of anything drawn in a band of rows.
  const right = (png: Buffer, top: number, bottom: number) => {
    const a = decodePng(png), b = decodePng(blank('sender'));
    let max = -1;
    for (let y = top; y < bottom; y++) for (let x = 0; x < 1200; x++) {
      const o = (y * 1200 + x) * 3;
      if (a.data[o] !== b.data[o] || a.data[o + 1] !== b.data[o + 1] || a.data[o + 2] !== b.data[o + 2]) max = Math.max(max, x);
    }
    return max;
  };
  const long = renderLinkCard(blank('sender'), {
    ...PEACE, name: 'Oluwaseyifunmilayo Adébáyọ Ọlátúnjí-Bámidélé', item: 'Samsung Galaxy S24 Ultra 512GB, titanium black, boxed with two cases and a charger', amount: 999_999_999_999,
  });
  assert.ok(right(long, N.baseline - 90, N.baseline + 20) <= N.x! + N.maxWidth + 2);
  assert.ok(right(long, I.baseline - 30, I.baseline + 10) <= I.x! + I.maxWidth + 2);
  assert.ok(right(long, I.baseline - 30, I.baseline + 10) > I.x! + I.maxWidth - 60, 'the item runs to the edge, cut');
  // A medium name shrinks to fit without being cut: wider than at the largest size would allow, still inside.
  const medium = renderLinkCard(blank('sender'), { ...PEACE, name: 'Chukwuemekanwa A.' });
  assert.ok(right(medium, N.baseline - 90, N.baseline + 20) <= N.x! + N.maxWidth);
});

test('link card text: accents kept, dot-below letters drawn, missing letters fall back, emoji dropped from the item', () => {
  const { name: N, item: I } = LINK_CARD_GLYPHS;
  assert.equal(cardText(N, 'Adébáyọ̀ Ṣ.', false), 'Adébáyọ Ṣ.');          // the tone mark over ọ has no glyph: left off
  assert.equal(cardText(N, 'Ǹnamdi', false), 'Nnamdi');                   // no Ǹ in the font: its letter without the accent
  assert.equal(cardText(N, 'Ƙabiru', false), null);                        // a letter with nothing near it: no name
  assert.equal(cardText(N, '王小明', false), null);
  assert.equal(cardText(N, 'Peace 😀', false), null);
  assert.equal(cardText(I, 'Cake 🎂  for  Tolu’s party…', true), 'Cake for Tolu’s party…');
  assert.equal(cardText(I, '🎂🎂', true), null);
  assert.equal(cardText(I, '', true), null);
  assert.equal(cardText(I, null, true), null);
  // A name that can't be drawn: the card says who it is by role; an item that can't is left off. Still a good card.
  const img = drawLinkCard(decodePng(blank('recipient')), { ...PEACE, variant: 'recipient', name: 'Ƙabiru', item: '🎂' });
  assert.equal(img.width, 1200);
  assert.equal(nameless('recipient'), 'Your seller');
  assert.equal(nameless('sender'), 'Your buyer');
  // An amount with no glyph (never happens: digits and commas) is an error the server turns into Cleer's card.
  assert.throws(() => drawLinkCard(decodePng(blank('sender')), { ...PEACE, amount: NaN }), /LINK_CARD_AMOUNT/);
});

test('link card render time', () => {
  const b = blank('sender');
  renderLinkCard(b, PEACE);
  const t = process.hrtime.bigint();
  for (let i = 0; i < 5; i++) renderLinkCard(b, { ...PEACE, amount: 5000 + i });
  const ms = Number(process.hrtime.bigint() - t) / 1e6 / 5;
  console.log(`link card render: ${ms.toFixed(1)} ms, ${renderLinkCard(b, PEACE).length} bytes`);
  // The function has 10 s and a fraction of a CPU: well inside even at a tenth of this machine's speed.
  assert.ok(ms < 500, `${ms} ms`);
  assert.ok(renderLinkCard(b, PEACE).length < 300_000, 'small enough for WhatsApp to show');
});

// ---- Serving --------------------------------------------------------------------------------------------------------

const SITE = 'https://testing.cleerpayments.com';
function deps(ag: any, creator: any = peace, over: Partial<LinkDeps> = {}): LinkDeps & { looked: string[] } {
  const looked: string[] = [];
  return {
    looked,
    site: SITE,
    appPage: async () => PAGE,
    lookup: async (code) => { looked.push(code); return ag && code === ag.shortCode ? { ag, creator } : null; },
    blank: async (b) => blank(b),
    ...over,
  };
}
const meta = (html: string, prop: string) => html.match(new RegExp(`<meta (?:property|name)="${prop}" content="([^"]*)">`))?.[1] ?? null;
const now = { ...open, linkExpiresAt: new Date(Date.now() + 86_400_000).toISOString() };

test('link page: an open deal’s page points at its card; the address carries only the code', async () => {
  const d = deps(now);
  const r = await serveLink('/a/c2sf-2lcn-2bj4', d);
  assert.equal(r.statusCode, 200);
  assert.equal(meta(r.body, 'og:image'), `${SITE}/a/C2SF-2LCN-2BJ4.png?v=${LINK_CARD_VERSION}`);
  assert.equal(meta(r.body, 'og:image:width'), '1200');
  assert.equal(meta(r.body, 'og:image:height'), '628');
  assert.equal(meta(r.body, 'og:image:type'), 'image/png');
  assert.equal(meta(r.body, 'twitter:card'), 'summary_large_image');
  assert.equal(meta(r.body, 'og:title'), 'Peace wants to pay you through Cleer');
  assert.equal(meta(r.body, 'og:image:alt'), 'Peace wants to pay you through Cleer');
  assert.equal((r.body.match(/twitter:card/g) ?? []).length, 1, 'the page’s own twitter tag goes');
  assert.doesNotMatch(meta(r.body, 'og:image')!, /5000|5,000|massage|Peace|Okafor/);
  assert.deepEqual(d.looked, ['C2SF-2LCN-2BJ4']);
});

test('link page: a link that shows nothing of its deal points at Cleer’s own card, never the deal’s', async () => {
  const generic = `${SITE}${blankCardPath('generic')}`;
  for (const [why, ag, path] of [
    ['locked', { ...now, invitedPhone: '+2348000000000' }, '/a/C2SF-2LCN-2BJ4'],
    ['expired', { ...now, linkExpiresAt: '2026-01-01T00:00:00Z' }, '/a/C2SF-2LCN-2BJ4'],
    ['accepted', { ...now, acceptedAt: '2026-12-29T00:00:00Z', status: 'FUNDED' }, '/a/C2SF-2LCN-2BJ4'],
    ['guest order', { ...now, paymentLinkId: 'p', acceptBy: '2027-01-01T00:00:00Z' }, '/a/C2SF-2LCN-2BJ4'],
    ['unknown', null, '/a/ZZZZ-ZZZZ'],
    ['not a code', null, '/a/x'],
  ] as const) {
    const r = await serveLink(path, deps(ag));
    assert.equal(meta(r.body, 'og:image'), generic, why);
    assert.equal(meta(r.body, 'twitter:card'), 'summary_large_image', why);
  }
  // A deal paying into a bank account the buyer named: nothing about the deal until the account's owner signs in, so
  // neither the picture nor the words name the buyer, the amount or the item (owner decision, 30 Dec 2026).
  const bank = await serveLink('/a/C2SF-2LCN-2BJ4', deps({ ...now, payoutLocked: true }));
  assert.equal(meta(bank.body, 'og:image'), generic);
  assert.equal(meta(bank.body, 'og:title'), 'Someone wants to pay you through Cleer');
  assert.doesNotMatch(String(meta(bank.body, 'og:title')) + meta(bank.body, 'og:description') + meta(bank.body, 'og:image:alt'), /Peace|Okafor|5,?000|massage/);
  const card = await serveLink('/a/C2SF-2LCN-2BJ4.png', deps({ ...now, payoutLocked: true }));
  assert.ok(Buffer.from(card.body, 'base64').equals(blank('generic')));
  // A guest order and an unknown code say nothing of the deal in words either.
  assert.equal(meta((await serveLink('/a/C2SF-2LCN-2BJ4', deps({ ...now, paymentLinkId: 'p', acceptBy: '2027-01-01T00:00:00Z' }))).body, 'og:title'), GENERAL_PREVIEW.title);
});

test('link page: no picture at all when the cards can’t be had or the site isn’t https; a failed lookup is general', async () => {
  let r = await serveLink('/a/C2SF-2LCN-2BJ4', deps(now, peace, { blank: async () => null }));
  assert.equal(meta(r.body, 'og:image'), null);
  assert.equal(meta(r.body, 'twitter:card'), null);
  assert.equal(meta(r.body, 'og:title'), 'Peace wants to pay you through Cleer');
  r = await serveLink('/a/C2SF-2LCN-2BJ4', deps(now, peace, { blank: async () => { throw new Error('down'); } }));
  assert.equal(meta(r.body, 'og:image'), null);
  r = await serveLink('/a/C2SF-2LCN-2BJ4', deps(now, peace, { site: '' }));
  assert.equal(meta(r.body, 'og:image'), null);
  // Only the deal's own blank missing: Cleer's card.
  r = await serveLink('/a/C2SF-2LCN-2BJ4', deps(now, peace, { blank: async (b) => (b === 'generic' ? blank(b) : null) }));
  assert.equal(meta(r.body, 'og:image'), `${SITE}${blankCardPath('generic')}`);
  r = await serveLink('/a/C2SF-2LCN-2BJ4', deps(now, peace, { lookup: async () => { throw new Error('db'); } }));
  assert.equal(meta(r.body, 'og:title'), GENERAL_PREVIEW.title);
  assert.equal(meta(r.body, 'og:image'), `${SITE}${blankCardPath('generic')}`);
});

test('link card route: /a/<code>.png is the deal’s card, short-cached; anything that shows nothing is Cleer’s card', async () => {
  assert.equal(linkCardCode('/a/c2sf-2lcn-2bj4.png'), 'C2SF-2LCN-2BJ4');
  for (const bad of ['/a/C2SF.png/x', '/a/../x.png', '/a/x.png', '/a/C2SF-2LCN-2BJ4.jpg', '/a/C2SF-2LCN-2BJ4']) assert.equal(linkCardCode(bad), null, bad);

  const r = await serveLink('/a/C2SF-2LCN-2BJ4.png', deps(now));
  assert.equal(r.statusCode, 200);
  assert.equal(r.isBase64Encoded, true);
  assert.equal(r.headers['Content-Type'], 'image/png');
  assert.equal(r.headers['Cache-Control'], 'public, max-age=600');
  const png = Buffer.from(r.body, 'base64');
  assert.deepEqual([decodePng(png).width, decodePng(png).height], [1200, 628]);
  assert.ok(!png.equals(blank('sender')) && !png.equals(blank('generic')));

  // Locked, expired, unknown, a bad path, a lookup that fails, a card that can't be drawn: Cleer's own card, as is.
  for (const [why, d, path] of [
    ['locked', deps({ ...now, invitedPhone: '+2348000000000' }), '/a/C2SF-2LCN-2BJ4.png'],
    ['expired', deps({ ...now, linkExpiresAt: '2026-01-01T00:00:00Z' }), '/a/C2SF-2LCN-2BJ4.png'],
    ['unknown', deps(null), '/a/ZZZZ-ZZZZ.png'],
    ['bad path', deps(now), '/a/x.png'],
    ['lookup fails', deps(now, peace, { lookup: async () => { throw new Error('db'); } }), '/a/C2SF-2LCN-2BJ4.png'],
    ['blank broken', deps(now, peace, { blank: async (b) => (b === 'generic' ? blank(b) : Buffer.from('not a png')) }), '/a/C2SF-2LCN-2BJ4.png'],
  ] as const) {
    const res = await serveLink(path, d);
    assert.equal(res.statusCode, 200, why);
    assert.ok(Buffer.from(res.body, 'base64').equals(blank('generic')), why);
  }
  // Not even Cleer's card: a 404 nobody keeps, never a broken picture.
  const none = await serveLink('/a/C2SF-2LCN-2BJ4.png', deps(now, peace, { blank: async () => null }));
  assert.deepEqual([none.statusCode, none.headers['Cache-Control']], [404, 'no-store']);
  // The picture's request never reads the page.
  let pages = 0;
  await serveLink('/a/C2SF-2LCN-2BJ4.png', deps(now, peace, { appPage: async () => { pages++; return PAGE; } }));
  assert.equal(pages, 0);
});

test('link card blanks: each is a 1200×628 PNG under the version the function draws for', () => {
  for (const b of ['sender', 'recipient', 'generic'] as const) {
    assert.match(blankCardPath(b), new RegExp(`^/link-card/${LINK_CARD_VERSION}-${b}\\.png$`));
    const img = decodePng(blank(b));
    assert.deepEqual([img.width, img.height], [1200, 628], b);
  }
});
