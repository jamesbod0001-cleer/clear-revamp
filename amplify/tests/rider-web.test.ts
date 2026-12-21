import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { riderWebAction, riderWebPage } from '../functions/shared/rider-web';
import { sha256 } from '../functions/shared/proof-chain';
const token = 'a'.repeat(43);
function seed() {
  const db = new FakeDb();
  db.seed('RiderAccess', { id: sha256(token), shipmentId: 's', phone: '+2348035551234', expiresAt: new Date(Date.now() + 60_000).toISOString() });
  db.seed('Shipment', { id: 's', agreementId: 'a', method: 'RIDER', status: 'BOOKED', riderPhone: '+2348035551234', riderRef: 'ABC123', sellerId: 'seller', buyerId: 'buyer', participants: ['buyer', 'seller'] });
  db.seed('Agreement', { id: 'a', status: 'IN_PROGRESS', activeShipmentId: 's' });
  return db;
}
const apply = async () => 'Recorded';
test('rider link only exposes minimal delivery state and rejects expired/changed assignments', async () => {
  const db = seed();
  // Before pickup the rider sees who and where to collect from, never the buyer: that comes once the parcel moves.
  assert.deepEqual(await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply), {
    ref: 'ABC123', status: 'BOOKED', agreementStatus: 'IN_PROGRESS', canAct: true, declined: false, canPass: true, payment: null,
    accepted: false, arrived: false, step: 0, atDoor: false, done: false, item: null,
    // The waits on a failed delivery: no times yet, two attempts, the door and seller waits from the rules.
    atDoorAt: null, atSellerAt: null, attemptsLeft: 2, doorWaitMs: 600_000, returnCodeWaitMs: 1_800_000,
    extra: null, move: null, newAddress: null,
    pickup: { name: null, phone: null, address: null }, buyer: null, dropArea: null, dropKm: null,
  });
  db.table('Shipment').get('s')!.riderPhone = '+2348000000000';
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply), /LINK_EXPIRED/);
});
test('GPS updates require a valid scoped link, valid coordinates and are throttled', async () => {
  const db = seed();
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'location', lat: 100, lng: 3 }, apply), /INVALID_LOCATION/);
  for (let i = 0; i < 2; i++) await riderWebAction(db.client(), { riderToken: token, action: 'location', lat: 6.5, lng: 3.4, accuracyM: 10 }, apply);
  assert.equal(db.rows('DeliveryEvent').length, 1);
  assert.equal(db.table('Shipment').get('s')!.lastLat, 6.5);
  db.table('Agreement').get('a')!.status = 'DISPUTED';
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'location', lat: 6, lng: 3 }, apply), /NOT_ACTIVE/);
});
test('rider cannot jump to delivered without pickup and the buyer code', async () => {
  const db = seed();
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'delivered', code: '123456' }, apply), /INVALID_STEP/);
  db.table('Shipment').get('s')!.status = 'PICKED_UP';
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'delivered' }, apply), /CODE_REQUIRED/);
});
test('rider page keeps tokens out of query strings and applies a restrictive CSP', () => {
  const page = riderWebPage();
  assert.match(page.headers['Content-Security-Policy'], /frame-ancestors 'none'/);
  assert.match(page.body, /location.hash/);
  assert.match(page.body, /history.replaceState/);
  assert.match(page.body, /clearWatch/);
});

test('rider sees a buyer/admin terminal update but cannot keep changing delivery', async () => {
  const db = seed(); db.table('Shipment').get('s')!.status = 'CONFIRMED';
  const state = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply);
  assert.equal(state.status, 'CONFIRMED'); assert.equal(state.canAct, false);
  await assert.rejects(riderWebAction(db.client(), { riderToken: token, action: 'pickup' }, apply), /NOT_ACTIVE/);
  assert.match(riderWebPage().body, /setInterval/);
  assert.match(riderWebPage().body, /document.hidden/);
});

test('rider must accept and arrive before pickup, and the pickup code is created once for the seller only', async () => {
  const db = seed();
  const client = db.client();
  await assert.rejects(riderWebAction(client, { riderToken: token, action: 'pickup', code: '1234' }, apply, undefined, 'k'), /INVALID_STEP/);
  await riderWebAction(client, { riderToken: token, action: 'accept' }, apply, undefined, 'k');
  await assert.rejects(riderWebAction(client, { riderToken: token, action: 'pickup', code: '1234' }, apply, undefined, 'k'), /INVALID_STEP/);
  await riderWebAction(client, { riderToken: token, action: 'arrived' }, apply, undefined, 'k');
  await assert.rejects(riderWebAction(client, { riderToken: token, action: 'pickup', code: '12' }, apply, undefined, 'k'), /CODE_REQUIRED/);
  const first = await riderWebAction(client, { riderToken: token, action: 'get' }, apply, undefined, 'k');
  const again = await riderWebAction(client, { riderToken: token, action: 'get' }, apply, undefined, 'k');
  assert.equal(first.accepted, true);
  assert.equal(first.arrived, true);
  assert.equal(first.step, 1);
  assert.equal(again.step, 1);
  const codes = db.rows('Activity').filter((a: any) => a.heading === 'Rider pickup code');
  assert.equal(codes.length, 1, 'the pickup code is sent once');
  assert.equal(codes[0].userId, 'seller');
  assert.doesNotMatch(JSON.stringify(first), /pickupCode|Activity/);
});

/** Runs the rider page's own script against a small stand-in for the browser, so its buttons can be pressed. */
function loadRiderPage(reply: (body: any) => any) {
  const html = riderWebPage().body;
  const ids = [...html.matchAll(/\sid="([^"]+)"/g)].map(m => m[1]);
  const elements = new Map<string, any>();
  // getElementById returns the first element with an id, as a browser does.
  for (const id of ids) if (!elements.has(id)) elements.set(id, { id, hidden: false, disabled: false, checked: false, value: '', textContent: '', innerHTML: '', files: [], style: {}, appendChild() {} });
  const sent: any[] = [];
  const script = html.slice(html.indexOf('>', html.indexOf('<script')) + 1, html.indexOf('</script>'));
  const env = {
    location: { hash: '#' + token, pathname: '/', search: '' }, history: { replaceState() {} },
    document: { hidden: false, getElementById: (id: string) => elements.get(id) ?? null, createElement: () => ({ style: {} }), addEventListener() {} },
    window: { addEventListener() {} }, navigator: {}, setInterval() {},
    fetch: async (_url: string, init: any) => { const body = JSON.parse(init.body); sent.push(body); const r = reply(body); return { ok: !r.error, json: async () => (r.error ? { message: r.error } : r) }; },
  };
  new Function(...Object.keys(env), script)(...Object.values(env));
  const settle = async () => { for (let i = 0; i < 20; i++) await new Promise(r => setImmediate(r)); };
  return { ids, elements, sent, settle, script };
}

test('rider page: every element id is unique and every id the script uses exists', () => {
  const { ids, script } = loadRiderPage(() => ({}));
  assert.deepEqual(ids.filter((id, i) => ids.indexOf(id) !== i), []);
  for (const [, id] of script.matchAll(/\$\('([A-Za-z]+)'\)/g)) assert.ok(ids.includes(id), `missing element ${id}`);
});

test('rider page: "Accept job" sends accept, and a job with a fee is accepted in one tap on a button that names the fee', async () => {
  const booked = { ref: 'ABC123', status: 'BOOKED', agreementStatus: 'IN_PROGRESS', canAct: true, payment: null, accepted: false, arrived: false, step: 0 };
  const page = loadRiderPage(body => body.action === 'get' ? booked : { ok: true, message: 'Job accepted. Head to pickup.' });
  await page.settle();
  const button = page.elements.get('acceptJob');
  assert.equal(button.disabled, false);
  assert.equal(page.elements.get('acceptCheck').hidden, true, 'no fee to tick when the seller pays the rider directly');
  button.onclick();
  await page.settle();
  assert.ok(page.sent.some(b => b.action === 'accept'), 'the button sends the accept action');

  // A fee job waits at CREATED until the rider accepts. One button: the tick box on the job card, then "Accept job".
  const waiting = { ...booked, status: 'CREATED', canAct: false, canPass: true, dropArea: 'Ikeja, Lagos', dropKm: 4.2, item: 'Phone',
    pickup: { name: 'Adaeze', address: 'Allen Avenue, Ikeja' }, payment: { amount: 2500, currency: 'NGN', status: 'AWAITING_RECIPIENT', accepted: false, needsIdentity: false, bankLast4: null } };
  const fee = loadRiderPage(body => body.action === 'get' ? waiting : { ok: true, message: 'Fee accepted.' });
  await fee.settle();
  assert.equal(fee.elements.get('title').textContent, 'New delivery job');
  assert.match(fee.elements.get('jobTable').innerHTML, /Drop-off<\/span><b>Ikeja, Lagos · about 4\.2 km/);
  assert.match(fee.elements.get('jobTable').innerHTML, /You get<\/span><b>₦2,500 · Cleer pays it to your bank/);
  // One tap (21 Dec 2026): the button names the fee, so tapping it is accepting the fee. No separate tick box.
  assert.equal(fee.elements.get('acceptCheck').hidden, true, 'no tick box to find first');
  assert.equal(fee.elements.get('pay').hidden, true, 'no separate fee card before the job');
  assert.equal(fee.elements.get('acceptJob').textContent, 'Accept job · ₦2,500');
  assert.equal(fee.elements.get('acceptJob').disabled, false);
  await fee.elements.get('acceptJob').onclick();
  await fee.settle();
  const accepted = fee.sent.find(b => b.action === 'acceptFee');
  assert.ok(accepted && accepted.bankCode === undefined && accepted.identifier === undefined, 'accepting sends no bank or ID');

  // Accepted but not paid in: the wait screen, never the pickup step.
  const unpaid = { ...waiting, accepted: true, canPass: false, payment: { ...waiting.payment, status: 'AWAITING_FUNDING', accepted: true } };
  const wait = loadRiderPage(body => body.action === 'get' ? unpaid : { ok: true });
  await wait.settle();
  assert.equal(wait.elements.get('title').textContent, 'Wait: your delivery fee hasn’t been paid yet. Don’t pick up.');
  assert.match(wait.elements.get('body').textContent, /This page changes by itself/);
  assert.equal(wait.elements.get('waitRow').hidden, false);
  assert.equal(wait.elements.get('arriveRow').hidden, true);
  assert.equal(wait.elements.get('pickRow').hidden, true);
  const gets = wait.sent.filter(b => b.action === 'get').length;
  await wait.elements.get('checkAgain').onclick();
  assert.equal(wait.sent.filter(b => b.action === 'get').length, gets + 1, '"Check again" reloads the job');

  // Paid in: "Your fee is secured." on the way to pickup.
  const go = loadRiderPage(body => body.action === 'get' ? { ...unpaid, status: 'BOOKED', canAct: true, payment: { ...unpaid.payment, status: 'FUNDED' } } : { ok: true });
  await go.settle();
  assert.equal(go.elements.get('secured').hidden, false);
  assert.equal(go.elements.get('stepLine').textContent, 'Step 2 of 5 · Go to the seller');

  // After delivery the fee card asks for the bank, with the ID check for a rider not yet verified.
  const delivered = { ...booked, status: 'DELIVERED', canAct: false, done: true, step: 3, payment: { amount: 1500, currency: 'NGN', status: 'READY_FOR_RELEASE', accepted: true, needsIdentity: true, needsBank: true, bankDue: true, bankLast4: null } };
  const bank = loadRiderPage(body => body.action === 'get' ? delivered : body.action === 'banks' ? { banks: [{ code: '058', name: 'GTBank' }] } : { ok: true, message: 'Bank added.' });
  await bank.settle();
  assert.equal(bank.elements.get('bankFields').hidden, false);
  assert.equal(bank.elements.get('idFields').hidden, false);
  assert.equal(bank.elements.get('bankNext').hidden, false, 'tells the rider they won’t be asked again');
  assert.equal(bank.elements.get('stepLine').textContent, 'All done');
  bank.elements.get('bank').value = '058'; bank.elements.get('account').value = '0123456789';
  await bank.elements.get('payee').onclick();
  await bank.settle();
  assert.ok(!bank.sent.some(b => b.action === 'payee'), 'the ID is required before the bank is sent');
});

test('rider page: language chips switch the words and are remembered', async () => {
  const page = loadRiderPage(body => body.action === 'get' ? { ref: 'ABC123', status: 'BOOKED', canAct: true, accepted: false, payment: null } : { ok: true });
  await page.settle();
  assert.equal(page.elements.get('langen').className, 'on');
  page.elements.get('langpcm').onclick();
  assert.equal(page.elements.get('langpcm').className, 'on');
  assert.equal(page.elements.get('langen').className, '');
  assert.equal(page.elements.get('introSafe').textContent, 'Cleer no go ever ask you make you pay money to collect work.');
});

test('rider page: "I couldn’t deliver" asks why, needs a reason or words, and the seller’s return code confirms it', async () => {
  const onWay = { ref: 'ABC123', status: 'OUT_FOR_DELIVERY', canAct: true, accepted: true, arrived: true, atDoor: false, payment: null,
    pickup: { name: 'Adaeze' }, buyer: { name: 'Tunde', address: '14 Adeniyi Jones Ave', phone: '08030000142' } };
  const page = loadRiderPage(body => body.action === 'get' ? onWay : { ok: true, message: 'Recorded.' });
  await page.settle();
  assert.equal(page.elements.get('locRow').hidden, false, 'location sharing is on the card while delivering');
  assert.match(page.elements.get('jobTable').innerHTML, /Person<\/span><b>Tunde · 0803 ••• 0142/, 'the buyer’s number is shown masked');
  page.elements.get('cantDeliver').onclick();
  assert.equal(page.elements.get('title').textContent, 'I couldn’t deliver');
  assert.equal(page.elements.get('stepLine').textContent, 'Step 5 of 5 · On hold');
  assert.equal(page.elements.get('gateRow').hidden, true);
  assert.equal(page.elements.get('cantNote').textContent, 'Taking it back: if Tunde calls you, tap “Buyer called, go again”. If not, take it back to Adaeze.');
  await page.elements.get('reportCant').onclick();
  assert.ok(!page.sent.some(b => b.action === 'couldntDeliver' || b.action === 'problem'), 'nothing is reported without a reason');
  page.elements.get('cUNREACHABLE').checked = true;
  await page.elements.get('reportCant').onclick();
  await page.settle();
  assert.deepEqual(page.sent.find(b => b.action === 'couldntDeliver')?.reason, 'UNREACHABLE');

  const back = loadRiderPage(body => body.action === 'get' ? { ...onWay, status: 'RETURNING' } : { ok: true, message: 'Parcel returned. Thank you.' });
  await back.settle();
  assert.equal(back.elements.get('backRow').hidden, false);
  assert.equal(back.elements.get('stepLine').textContent, 'Return trip · back to Adaeze', 'the return is its own path, not one of the five steps');
  assert.equal(back.elements.get('steps').hidden, true);
  assert.equal(back.elements.get('locRow').hidden, true, 'location stops once not delivering');
  assert.equal(back.elements.get('backAsk').textContent, 'Give the parcel back to Adaeze. Ask for their 4-digit return code and type it here.');
  assert.equal(back.elements.get('rcodeL').textContent, 'Seller’s 4-digit return code');
  assert.equal(back.sent.some(b => b.action === 'returned'), false);
  back.elements.get('rcode').value = '3306';
  await back.elements.get('returned').onclick();
  assert.equal(back.sent.find(b => b.action === 'returned')?.code, '3306', 'the return code goes to Cleer to check');
});

test('rider page: the bank page from WhatsApp shows the job, the account name first, and says honestly when money moves', async () => {
  const html = riderWebPage().body;
  const script = html.slice(html.indexOf('>', html.indexOf('<script')) + 1, html.indexOf('</script>'));
  assert.match(script, /bankShow:'We show you the account name before any money moves\. Check that it is yours\.'/);
  // "Sent" only once the fee is actually being paid out; otherwise the rider is told when it will be.
  assert.match(script, /t\(paying\?'sentWay':done\?'bankSoon':'bankSaved'/);
  // No help or chat text asks for a PIN, password or money.
  assert.doesNotMatch(html, /enter your PIN|send (us )?money|pay to (accept|take)/i);
});

test('a refused rider action is always explained in a sentence, never a bare code', async () => {
  const { riderMessage } = await import('../functions/shared/rider-web');
  const db = seed();
  const shown = async (input: any) => riderMessage(await riderWebAction(db.client(), { riderToken: token, ...input }, apply).then(() => assert.fail('expected a refusal'), e => e));
  const refusals = [
    await shown({ action: 'delivered', code: '123456' }), // not picked up yet
    await shown({ action: 'pickup', code: '1234' }), // not accepted yet
    await shown({ action: 'problem', note: 'no' }),
    await shown({ action: 'location', lat: 100, lng: 3 }),
    await shown({ action: 'dance' }),
    riderMessage(await riderWebAction(db.client(), { riderToken: 'short', action: 'get' }, apply).catch(e => e)),
    riderMessage(new Error('SOMETHING_NEW|SOMETHING_NEW')), riderMessage(new Error('SOMETHING_NEW')), riderMessage(new Error('DeliveryEvent create failed: x')),
  ];
  db.table('Shipment').get('s')!.status = 'PICKED_UP';
  refusals.push(await shown({ action: 'delivered', code: '' }));
  for (const text of refusals) { assert.match(text, /^[A-Z][^_|]*[a-z][^_|]*\.$/, text); assert.doesNotMatch(text, /[A-Z]{3,}_[A-Z]/); }
  assert.match(refusals[refusals.length - 1], /6-digit/);
  assert.equal(riderMessage(new Error('NOT_AT_DESTINATION|You do not seem to be at the delivery address yet.')), 'You do not seem to be at the delivery address yet.');
});

test('the rider sees the seller to collect from, and the buyer’s name, address and phone only once the parcel moves', async () => {
  const { sealAddress } = await import('../functions/shared/courier-quote');
  const db = seed();
  db.seed('User', { id: 'seller', firstName: 'Ada', lastName: 'Okafor', phoneNumber: '+2348012345678' });
  const held = sealAddress('k', { name: 'Tolu Ade', address: '5 Bode Thomas Street, Surulere, opposite the filling station', state: 'Lagos', phone: '+2348098765432' } as any);
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, description: 'Brazilian straight wig 18 inches, HD lace', deliveryDropoff: held });
  db.seed('Shipment', { ...db.table('Shipment').get('s')!, orderedById: 'seller' });
  const before = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, undefined, 'k');
  assert.deepEqual(before.pickup, { name: 'Ada', phone: '+2348012345678', address: null });
  assert.equal(before.buyer, null);
  assert.equal(before.item, 'Brazilian straight wig 18 inches, HD la…');
  db.seed('Shipment', { ...db.table('Shipment').get('s')!, status: 'PICKED_UP' });
  const moving = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, undefined, 'k');
  assert.deepEqual(moving.buyer, { name: 'Tolu', address: '5 Bode Thomas Street, Surulere, opposite the filling station', phone: '+2348098765432', altPhone: null });
  assert.equal(moving.step, 2);
});

test('before pickup the rider is told the area the parcel goes to, never the street', async () => {
  const { sealAddress } = await import('../functions/shared/courier-quote');
  const db = seed();
  const held = sealAddress('k', { name: 'Tolu Ade', address: '5 Bode Thomas Street', city: 'Surulere', state: 'Lagos', phone: '+2348098765432' } as any);
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, deliveryDropoff: held });
  db.seed('Shipment', { ...db.table('Shipment').get('s')!, orderedById: 'seller' });
  const before = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, undefined, 'k');
  assert.equal(before.dropArea, 'Surulere, Lagos');
  assert.equal(before.buyer, null);
  assert.doesNotMatch(JSON.stringify(before), /Bode Thomas|8098765432/);
});

test('an address the seller typed for the rider: the buyer’s own first name and phone go with it, not the address as a name', async () => {
  const db = seed();
  db.seed('User', { id: 'buyer', firstName: 'Tolu', lastName: 'Ade', phoneNumber: '+2348098765432' });
  db.seed('Shipment', { ...db.table('Shipment').get('s')!, orderedById: 'seller', status: 'PICKED_UP',
    dropoff: { name: '12 Admiralty Way · opposite Mega Chicken', address: '12 Admiralty Way · opposite Mega Chicken', state: 'Lagos', lat: 6.43, lng: 3.45 } });
  const moving = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, undefined, 'k');
  assert.deepEqual(moving.buyer, { name: 'Tolu', address: '12 Admiralty Way · opposite Mega Chicken', phone: '+2348098765432', altPhone: null, lat: 6.43, lng: 3.45 });
});

test('a job with no delivery address at all still tells the rider who to call, never a blank card', async () => {
  const db = seed();
  db.seed('User', { id: 'buyer', firstName: 'Tolu', phoneNumber: '+2348098765432' });
  db.seed('Shipment', { ...db.table('Shipment').get('s')!, orderedById: 'seller', status: 'PICKED_UP' });
  const moving = await riderWebAction(db.client(), { riderToken: token, action: 'get' }, apply, undefined, 'k');
  assert.deepEqual(moving.buyer, { name: 'Tolu', address: null, phone: '+2348098765432', altPhone: null });
  const html = riderWebPage().body;
  // The page asks the rider to call when there is no address, shows directions from the first step, and draws no fake map.
  assert.match(html, /askDrop:'No address yet\. Call \{s\} to ask where to deliver it\.'/);
  assert.match(html, /if\(fresh\|\|wait\|\|bk\)nav=/, 'directions to the seller from the very first step');
  assert.match(html, /nav\.askDrop\?t\('askDrop'/);
  assert.doesNotMatch(html, /class="map"/);
  for (const lang of ['pcm', 'yo', 'ha', 'ig']) assert.equal(html.split("askDrop:'").length, 6, lang);
});

test('rider page: a reload without the link’s # still finds the job, and a tap with no network is kept and sent later', async () => {
  const html = riderWebPage().body;
  const script = html.slice(html.indexOf('>', html.indexOf('<script')) + 1, html.indexOf('</script>'));
  const ids = [...html.matchAll(/\sid="([^"]+)"/g)].map(m => m[1]);
  const run = (hash: string, storage: Map<string, string>, online: boolean) => {
    const elements = new Map<string, any>();
    for (const id of ids) elements.set(id, { id, hidden: false, disabled: false, checked: false, value: '', textContent: '', innerHTML: '', files: [], style: {}, appendChild() {} });
    const sent: any[] = [];
    const localStorage = { getItem: (k: string) => storage.get(k) ?? null, setItem: (k: string, v: string) => { storage.set(k, v); } };
    const env = {
      location: { hash, pathname: '/', search: '' }, history: { replaceState() {} },
      document: { hidden: false, getElementById: (id: string) => elements.get(id) ?? null, createElement: () => ({ style: {} }), addEventListener() {} },
      window: { addEventListener() {}, localStorage }, navigator: {}, setInterval() {},
      fetch: async (_u: string, init: any) => { const body = JSON.parse(init.body); sent.push(body); if (!online && body.action !== 'get') throw new TypeError('Failed to fetch');
        return { ok: true, json: async () => (body.action === 'get' ? { ref: 'ABC123', status: 'BOOKED', canAct: true, accepted: false, step: 0 } : { ok: true, message: 'ok' }) }; },
    };
    new Function(...Object.keys(env), script)(...Object.values(env));
    return { elements, sent };
  };
  const settle = async () => { for (let i = 0; i < 20; i++) await new Promise(r => setImmediate(r)); };
  const storage = new Map<string, string>();
  run('#' + token, storage, true);
  await settle();
  // Reloaded: no # in the address any more, yet the job loads with the kept link.
  const reloaded = run('', storage, false);
  await settle();
  assert.ok(reloaded.sent.some(b => b.action === 'get' && b.riderToken === token));
  reloaded.elements.get('acceptJob').onclick();
  await settle();
  assert.equal(JSON.parse(storage.get('cleerRiderQueue') ?? '[]')[0]?.action, 'accept', 'the tap is kept for when the network is back');
  assert.equal(reloaded.elements.get('offline').hidden, false);
});

test('a rider can pass on a job before accepting it: the seller is told and the link stops working', async () => {
  const db = seed();
  const client = db.client();
  const done = await riderWebAction(client, { riderToken: token, action: 'decline' }, apply, undefined, 'k');
  assert.equal(done.closed, true);
  assert.ok(db.table('Shipment').get('s')!.riderDeclinedAt);
  assert.equal(db.rows('DeliveryEvent').at(-1)!.note, 'Rider passed on the job');
  assert.equal(db.rows('Activity').at(-1)!.userId, 'seller');
  await assert.rejects(riderWebAction(client, { riderToken: token, action: 'get' }, apply), /LINK_EXPIRED/);
});
test('passing on is refused once the rider has accepted', async () => {
  const db = seed();
  const client = db.client();
  await riderWebAction(client, { riderToken: token, action: 'accept' }, apply, undefined, 'k');
  await assert.rejects(riderWebAction(client, { riderToken: token, action: 'decline' }, apply, undefined, 'k'), /INVALID_STEP/);
  assert.equal((await riderWebAction(client, { riderToken: token, action: 'get' }, apply, undefined, 'k')).canPass, false);
});
test('the rider page has "Not for me", shows the account name before saving a bank, and can go back to WhatsApp', () => {
  const body = riderWebPage().body;
  assert.match(body, /id="passJob"/);
  assert.match(body, /post\('bankName'/);
  assert.match(body, /https:\/\/wa.me\//);
  assert.match(body, /view=bank/);
});

// Found by tapping through the real page in a browser engine against the real backend (9 Dec 2026).
test('rider page: “I’m at the gate” straight after pickup is one tap that is never dropped', async () => {
  const picked = { ref: 'ABC123', status: 'PICKED_UP', canAct: true, accepted: true, arrived: true, atDoor: false, payment: null, pickup: { name: 'Adaeze' }, buyer: { name: 'Tunde' } };
  const page = loadRiderPage(body => body.action === 'get' ? picked : { ok: true, message: 'The buyer has been told you are at the gate.' });
  await page.settle();
  await page.elements.get('atGate').onclick();
  await page.settle();
  // It used to send "on the way" first; the refresh that followed made the page busy and the gate tap was lost.
  assert.deepEqual(page.sent.filter(b => b.action !== 'get').map(b => b.action), ['atGate']);
});

test('rider page: after “Not for me” the rider sees “Job passed on”, not a link error from a refresh', async () => {
  const fresh = { ref: 'ABC123', status: 'BOOKED', canAct: true, canPass: true, accepted: false, payment: null, pickup: { name: 'Adaeze' } };
  const page = loadRiderPage(body => body.action === 'get' ? fresh : { ok: true, closed: true, message: 'Job passed on. Thank you.' });
  await page.settle();
  const before = page.sent.length;
  await page.elements.get('passJob').onclick();
  await page.settle();
  assert.deepEqual(page.sent.slice(before).map(b => b.action), ['decline'], 'no refresh of a link that is now closed');
  assert.equal(page.elements.get('message').textContent, 'Job passed on · thank you');
  assert.equal(page.elements.get('job').hidden, true);
});

test('rider page: after delivery the fee line is just the amount, and adding the bank says when it is paid', async () => {
  const delivered = { ref: 'ABC123', status: 'DELIVERED', canAct: false, done: true, step: 3, accepted: true, pickup: { name: 'Adaeze' },
    payment: { amount: 1500, currency: 'NGN', status: 'FUNDED', accepted: true, needsIdentity: false, needsBank: true, bankDue: true, bankLast4: null } };
  const page = loadRiderPage(body => body.action === 'get' ? delivered : body.action === 'banks' ? { banks: [{ code: '058', name: 'GTBank' }] } : body.action === 'bankName' ? { accountName: 'MUSA IBRAHIM' } : { ok: true, message: 'Bank added.' });
  await page.settle();
  assert.equal(page.elements.get('payStatus').textContent, '₦1,500', 'no second “Delivered. Add your bank” under the heading that says it');
  page.elements.get('bank').value = '058'; page.elements.get('account').value = '0123456789';
  await page.elements.get('account').oninput(); await page.settle();
  await page.elements.get('payee').onclick(); await page.settle();
  assert.equal(page.elements.get('message').textContent, 'Bank added. Your ₦1,500 is sent to it after a short safety check.');
});
