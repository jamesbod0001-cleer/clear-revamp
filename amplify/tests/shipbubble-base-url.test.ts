import test from 'node:test';
import assert from 'node:assert/strict';
import { ShipbubbleCourier } from '../functions/shared/providers/shipbubble';

async function firstUrl(base: string) {
  const urls: string[] = [];
  const real = globalThis.fetch;
  globalThis.fetch = (async (url: any) => { urls.push(String(url)); return new Response(JSON.stringify({ status: 'success', data: { results: [] } }), { status: 200 }); }) as any;
  try { await new ShipbubbleCourier(base, 'sb_sandbox_x').trackMany(['ORD1']); } finally { globalThis.fetch = real; }
  return urls[0];
}

test('the Shipbubble base URL works with or without /v1 and trailing slashes', async () => {
  const want = 'https://api.shipbubble.com/v1/shipping/labels/list/ORD1';
  for (const base of ['https://api.shipbubble.com', 'https://api.shipbubble.com/', 'https://api.shipbubble.com/v1', 'https://api.shipbubble.com/v1/', ' https://api.shipbubble.com/V1 ']) {
    assert.equal(await firstUrl(base), want, base);
  }
});
