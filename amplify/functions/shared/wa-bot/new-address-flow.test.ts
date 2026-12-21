import test from 'node:test';
import assert from 'node:assert/strict';
import { askNewAddress, newAddressTurn, NA_ADDR, NA_CONFIRM } from './new-address-flow';

const link = (p: string) => `https://testing.cleerpayments.com${p}`;

test('the buyer types the new address, confirms it, and it goes to the app’s delivery function', async () => {
  const sent: any[] = [];
  const d = { can: async () => true, give: async (_u: string, _d: string, dropoff: any) => { sent.push(dropoff); return { area: 'Lagos', km: 2, extra: null, pending: false }; } };
  const ask = askNewAddress('deal-1', 'K7P2QX');
  assert.equal(ask.session.step, NA_ADDR);
  assert.match(ask.out[0].text, /street, the area and the state/);
  // Missing the state: asked again.
  const again = await newAddressTurn('14 Allen Avenue Ikeja', undefined, ask.session, 'buyer', '+2348030000142', d, link);
  assert.match(again!.out[0].text, /I need the street, the area and the state/);
  const confirm = await newAddressTurn('14 Allen Avenue, Ikeja, Lagos', undefined, ask.session, 'buyer', '+2348030000142', d, link);
  assert.equal(confirm!.session!.step, NA_CONFIRM);
  assert.match(confirm!.out[0].text, /14 Allen Avenue, Ikeja, Lagos/);
  const done = await newAddressTurn('', 'wa_na_yes', confirm!.session, 'buyer', '+2348030000142', d, link);
  assert.deepEqual(sent, [{ address: '14 Allen Avenue, Ikeja', state: 'Lagos', phone: '+2348030000142' }]);
  assert.match(done!.out[0].text, /Sent to your rider/);
  assert.equal(done!.session, null);
});

test('a far address gets a pay link for the extra; a refusal shows the app’s words', async () => {
  const session = { step: NA_CONFIRM, dealId: 'deal-1', draft: { code: 'K7P2QX', address: '14 Allen Avenue, Ikeja', state: 'Lagos' } };
  const far = { can: async () => true, give: async () => ({ area: 'Lagos', km: 11, extra: 1750, pending: true, extraId: 'ride-extra-move-s' }) };
  const r = await newAddressTurn('YES', undefined, session, 'buyer', '+234803', far, link);
  assert.match(r!.out[0].text, /Pay ₦1,750 for the new address/);
  assert.match(r!.out[0].text, /agreements\/details\/ride-extra-move-s\?action=pay/);
  assert.match(r!.out[0].text, /it goes to the first address/);
  const no = { can: async () => true, give: async () => { throw new Error('ALREADY_CHANGED|You’ve already changed the address once. Call your rider if it needs to change again.'); } };
  const x = await newAddressTurn('', 'wa_na_yes', session, 'buyer', '+234803', no, link);
  assert.match(x!.out[0].text, /already changed the address once/);
  const stop = await newAddressTurn('cancel', undefined, session, 'buyer', '+234803', no, link);
  assert.match(stop!.out[0].text, /stays as it was/);
  assert.equal(await newAddressTurn('hello', undefined, { step: 'menu' }, 'buyer', '+234803', no, link), null, 'other chats are left alone');
});

test('before booking the chat says the seller prices the new address', async () => {
  const session = { step: NA_CONFIRM, dealId: 'deal-1', draft: { code: 'K7P2QX', address: '14 Allen Avenue, Ikeja', state: 'Lagos' } };
  const d = { can: async () => true, give: async () => ({ area: 'Lagos', km: null, extra: null, stage: 'beforeBooking' as const }) };
  const r = await newAddressTurn('yes', undefined, session, 'buyer', '+234803', d, link);
  assert.match(r!.out[0].text, /Address changed.*\n.*prices delivery to the new address in Lagos.*top up/s);
});
