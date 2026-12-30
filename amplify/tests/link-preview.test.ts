import test from 'node:test';
import assert from 'node:assert/strict';
import { dealPreview, firstNameOnly, GENERAL_PREVIEW, linkCode, withPreview, FALLBACK_PAGE } from '../functions/shared/link-preview';
import { readFileSync } from 'node:fs';

const open = { id: 'a', status: 'AWAITING_RECIPIENT', initiatorId: 'tunde', senderId: 'tunde', recipientId: null, amount: 450000, description: 'iPhone 13, 128 GB' };

test('WA-Share: a buyer’s link names them by first name and says the money is held; no amount, no item, no surname', () => {
  const p = dealPreview(open, 'Tunde Adeyemi');
  assert.equal(p.title, 'Tunde wants to pay you through Cleer');
  assert.match(p.description, /Held safely until delivery/);
  const all = p.title + p.description;
  assert.doesNotMatch(all, /450|₦|iPhone|Adeyemi/);
});

test('a seller’s request names the seller and says the buyer’s money is held', () => {
  const p = dealPreview({ ...open, initiatorId: 'adaeze', senderId: null, recipientId: 'adaeze' }, 'Adaeze');
  assert.equal(p.title, 'Adaeze asked you to pay through Cleer');
  assert.match(p.description, /held safely until you have what you paid for/);
});

test('closed, revoked, expired or nameless deals get the general preview', () => {
  const now = Date.parse('2026-12-10T12:00:00Z');
  for (const ag of [
    null,
    { ...open, status: 'CANCELLED' }, { ...open, status: 'RELEASED' }, { ...open, status: 'DRAFT' },
    { ...open, linkRevokedAt: '2026-12-09T00:00:00Z' },
    { ...open, linkExpiresAt: '2026-12-09T00:00:00Z' },
  ]) assert.deepEqual(dealPreview(ag, 'Tunde', now), GENERAL_PREVIEW);
  assert.deepEqual(dealPreview(open, ''), GENERAL_PREVIEW);
  assert.deepEqual(dealPreview(open, '1'), GENERAL_PREVIEW);
  // A funded deal still previews: the link is how the other side comes back to it.
  assert.equal(dealPreview({ ...open, status: 'FUNDED' }, 'Tunde').title, 'Tunde wants to pay you through Cleer');
});

test('a deal paying into a bank account the buyer named says only that someone wants to pay: no name, amount or item', () => {
  for (const ag of [{ ...open, payoutLocked: true }, { ...open, payoutLocked: true, status: 'FUNDED' }]) {
    const p = dealPreview(ag, 'Tunde Adeyemi');
    assert.equal(p.title, 'Someone wants to pay you through Cleer');
    assert.doesNotMatch(p.title + p.description, /Tunde|Adeyemi|450|₦|iPhone/);
  }
  // Closed or revoked: the general preview, as for any deal.
  assert.deepEqual(dealPreview({ ...open, payoutLocked: true, status: 'CANCELLED' }, 'Tunde'), GENERAL_PREVIEW);
});

test('only /a/<code> paths are read, and names are cleaned to one short word', () => {
  assert.equal(linkCode('/a/7kq2-m4pd'), '7KQ2-M4PD');
  assert.equal(linkCode('/a/7KQ2M4PD/'), '7KQ2M4PD');
  for (const bad of ['/a/', '/a/x', '/p/shop/item', '/a/../../etc', '/a/abc%20def', '/a/' + 'A'.repeat(30)]) assert.equal(linkCode(bad), null, bad);
  assert.equal(firstNameOnly('  Ngozi   Okafor '), 'Ngozi');
  assert.doesNotMatch(firstNameOnly('<script>alert(1)</script>') ?? '', /[<>()/]/);
  assert.equal(firstNameOnly(null), null);
});

test('the preview goes into the app’s own page; the old tags go, everything else stays; nothing can break out of the tag', () => {
  const page = readFileSync(new URL('../../apps/cleer_user/web/index.html', import.meta.url), 'utf8');
  const out = withPreview(page, { title: 'Tunde wants to pay you through Cleer', description: 'A "quoted" <b>line</b> & more' });
  assert.equal((out.match(/property="og:title"/g) ?? []).length, 1);
  assert.equal((out.match(/name="description"/g) ?? []).length, 1);
  assert.match(out, /content="Tunde wants to pay you through Cleer"/);
  assert.match(out, /content="A &quot;quoted&quot; &lt;b&gt;line&lt;\/b&gt; &amp; more"/);
  assert.match(out, /flutter_bootstrap\.js/);
  assert.match(out, /Content-Security-Policy/);
  // The fallback page starts the app too.
  assert.match(withPreview(FALLBACK_PAGE, GENERAL_PREVIEW), /og:title" content="Cleer · held safely until delivery"[\s\S]*flutter_bootstrap\.js/);
  // ...under the same Content-Security-Policy tag as index.html (written by scripts/web-csp.mjs --write).
  const tag = (html: string) => html.match(/<meta http-equiv="Content-Security-Policy" content="[^"]*">/g);
  assert.deepEqual(tag(FALLBACK_PAGE), tag(page));
  assert.match(tag(FALLBACK_PAGE)![0], /script-src 'self'[^;]*;[\s\S]*object-src 'none'/);
});
