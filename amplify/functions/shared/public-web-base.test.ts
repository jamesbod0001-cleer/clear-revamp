import test from 'node:test';
import assert from 'node:assert/strict';
test('WhatsApp card pictures come from this site by default, and never from anywhere else', async () => {
  const { cardBase } = await import('./public-web-base');
  const site = 'https://testing.cleerpayments.com';
  assert.equal(cardBase({ PUBLIC_WEB_BASE: site }), `${site}/wa`, 'unset: still sends the cards');
  assert.equal(cardBase({ PUBLIC_WEB_BASE: site, WHATSAPP_MEDIA_BASE: '' }), `${site}/wa`);
  assert.equal(cardBase({ PUBLIC_WEB_BASE: site, WHATSAPP_MEDIA_BASE: `${site}/wa/` }), `${site}/wa`);
  assert.equal(cardBase({ PUBLIC_WEB_BASE: site, WHATSAPP_MEDIA_BASE: 'off' }), '', 'switched off');
  assert.equal(cardBase({ PUBLIC_WEB_BASE: site, WHATSAPP_MEDIA_BASE: 'https://evil.example/wa' }), '', 'another address is refused');
  assert.equal(cardBase({ WHATSAPP_MEDIA_BASE: `${site}/wa` }), '', 'no site, no pictures');
});
