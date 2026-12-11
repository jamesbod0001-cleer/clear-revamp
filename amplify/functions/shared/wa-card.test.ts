import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { decodePng, encodePng } from './png';
import { amountText, cardAmount, cardFile, cardKey, CARD_STAGES, parseCardPath, renderCard } from './wa-card';
import { WA_CARD_GLYPHS } from './wa-card-glyphs';

const KEY = 'k'.repeat(40);
const blank = (stage: string) => readFileSync(new URL(`../../../apps/cleer_user/web/wa/base/${stage}.png`, import.meta.url));

test('png: decodes what it encodes, and decodes the cards drawn by the generator', () => {
  const data = Buffer.alloc(5 * 3 * 3);
  for (let i = 0; i < data.length; i++) data[i] = (i * 37) % 256;
  const img = decodePng(encodePng({ width: 5, height: 3, data }));
  assert.deepEqual([img.width, img.height], [5, 3]);
  assert.ok(img.data.equals(data));
  for (const stage of CARD_STAGES) {
    const card = decodePng(blank(stage));
    assert.deepEqual([card.width, card.height], [1200, 628], stage);
  }
  assert.throws(() => decodePng(Buffer.from('not a png')), /PNG_UNSUPPORTED/);
});

test('card address: signed stage and amount, refused when changed', () => {
  const file = cardFile({ stage: 'created', amount: 450000 }, KEY);
  assert.match(file, /^card\/c1-created-450000-[A-Za-z0-9_-]{22}\.png$/);
  assert.deepEqual(parseCardPath(`/wa/${file}`, KEY), { stage: 'created', amount: 450000 });
  // Another amount, another stage, another key, or a reshaped number: not Cleer's card.
  assert.equal(parseCardPath(`/wa/${file.replace('450000', '450001')}`, KEY), null);
  assert.equal(parseCardPath(`/wa/${file.replace('created', 'released')}`, KEY), null);
  assert.equal(parseCardPath(`/wa/${file}`, 'x'.repeat(40)), null);
  assert.equal(parseCardPath(`/wa/${file.replace('-450000-', '-0450000-')}`, KEY), null);
  assert.equal(parseCardPath(`/wa/${file}`, ''), null);
  assert.equal(parseCardPath('/wa/card/c1-hacked-450000-aaaaaaaaaaaaaaaaaaaaaa.png', KEY), null);
  assert.equal(parseCardPath(`/wa/${file}/../x`, KEY), null);
});

test('card address: the plain card without a key or a drawable amount', () => {
  assert.equal(cardFile({ stage: 'pay', amount: 5000 }, ''), 'wa-pay.png');
  assert.equal(cardFile({ stage: 'pay' }, KEY), 'wa-pay.png');
  assert.equal(cardFile({ stage: 'pay', amount: 0 }, KEY), 'wa-pay.png');
  assert.equal(cardFile({ stage: 'pay', amount: 'abc' }, KEY), 'wa-pay.png');
  assert.equal(cardFile({ stage: 'pay', amount: 1e15 }, KEY), 'wa-pay.png');
  assert.throws(() => cardFile({ stage: 'nope' as any, amount: 5 }, KEY), /WA_CARD_UNKNOWN/);
  // Kobo are rounded, as the messages round them.
  assert.equal(cardAmount('450000.4'), 450000);
  assert.equal(cardKey({ WA_CARD_KEY: 'short' }), '');
  assert.equal(cardKey({ WA_CARD_KEY: ` ${KEY} ` }), KEY);
});

test('amount text: naira sign and thousands commas', () => {
  assert.equal(amountText(450000), '₦450,000');
  assert.equal(amountText(1000), '₦1,000');
  assert.equal(amountText(999), '₦999');
  assert.equal(amountText(999_999_999_999), '₦999,999,999,999');
});

test('render: draws the amount in the card\'s amount space and leaves the rest alone', () => {
  const base = decodePng(blank('created'));
  const out = decodePng(renderCard(blank('created'), 450000));
  assert.deepEqual([out.width, out.height], [1200, 628]);
  const { x, baseline, maxWidth } = WA_CARD_GLYPHS.amount;
  let inside = 0, outside = 0;
  for (let y = 0; y < out.height; y++) for (let px = 0; px < out.width; px++) {
    const o = (y * out.width + px) * 3;
    if (out.data[o] === base.data[o] && out.data[o + 1] === base.data[o + 1] && out.data[o + 2] === base.data[o + 2]) continue;
    if (px >= x - 2 && px <= x + maxWidth && y >= baseline - 60 && y <= baseline + 15) inside++; else outside++;
  }
  assert.ok(inside > 500, `drawn pixels: ${inside}`);
  assert.equal(outside, 0);
  // The largest amount still fits, at a smaller size.
  assert.ok(renderCard(blank('released'), 999_999_999_999).length > 0);
});
