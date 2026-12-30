import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { answerItemIdentity, cleanImei, cleanVin, IMEI_ERROR, itemIdentityForStaff, luhnValid, readItemIdentity, setItemIdentity, VIN_ERROR } from './item-identity';

const NOW = '2026-12-28T10:00:00.000Z';
// 490154203237518 is the standard example IMEI with a good check digit.
const IMEI = '490154203237518';
const IMEI2 = '356938035643809';
const VIN = '1HGCM82633A004352';

function fakeClient(status: string, existing: any = null) {
  const deal = { id: 'd1', status, senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'] };
  const rows = new Map<string, any>(existing ? [['d1', { id: 'd1', ...existing }]] : []);
  const writes: string[] = [];
  return {
    deal, rows, writes,
    models: {
      Agreement: { get: async ({ id }: any) => ({ data: id === 'd1' ? deal : null }) },
      ItemIdentity: {
        get: async ({ id }: any) => ({ data: rows.get(id) ?? null }),
        create: async (input: any) => { writes.push('create'); rows.set(input.id, { ...input }); return { data: input }; },
        update: async (input: any) => { writes.push('update'); rows.set(input.id, { ...rows.get(input.id), ...input }); return { data: input }; },
        delete: async ({ id }: any) => { writes.push('delete'); rows.delete(id); return { data: { id } }; },
      },
    },
  };
}

test('IMEI: 15 digits with a good Luhn check digit, spaces and dashes ignored', () => {
  assert.equal(luhnValid(IMEI), true);
  assert.equal(luhnValid('490154203237519'), false);
  assert.equal(cleanImei(IMEI), IMEI);
  assert.equal(cleanImei('49-015420-323751-8'), IMEI);
  assert.equal(cleanImei('4901 5420 3237 518'), IMEI);
  assert.equal(cleanImei('490154203237519'), null, 'wrong check digit');
  assert.equal(cleanImei('49015420323751'), null, '14 digits');
  assert.equal(cleanImei('4901542032375180'), null, '16 digits');
  assert.equal(cleanImei('49015420323751A'), null);
  assert.equal(cleanImei(undefined), null);
});

test('VIN: 17 letters and digits, no I, O or Q, made capitals', () => {
  assert.equal(cleanVin(VIN), VIN);
  assert.equal(cleanVin('1hgcm82633a004352'), VIN);
  assert.equal(cleanVin('1HGCM 8263 3A00-4352'), VIN);
  assert.equal(cleanVin('1HGCM82633A00435'), null, '16 characters');
  assert.equal(cleanVin('1HGCM82633A0043521'), null, '18 characters');
  for (const bad of ['I', 'O', 'Q']) assert.equal(cleanVin(`1HGCM82633A00435${bad}`), null, bad);
  assert.equal(cleanVin('1HGCM82633A00435*'), null);
});

test('the seller records an IMEI before payment; the buyer reads it', async () => {
  const c = fakeClient('AWAITING_FUNDING');
  const out = await setItemIdentity(c, 'seller', { agreementId: 'd1', kind: 'IMEI', value: '4901 5420 3237 518', value2: IMEI2 }, NOW);
  assert.equal(out.identity?.value, IMEI);
  assert.equal(out.identity?.value2, IMEI2);
  assert.equal(out.canEdit, true);
  assert.deepEqual(c.writes, ['create']);
  assert.equal(c.rows.get('d1').enteredById, 'seller');
  assert.equal(c.rows.get('d1').enteredAt, NOW);
  const buyerView = await readItemIdentity(c, 'buyer', { agreementId: 'd1' });
  assert.equal(buyerView.identity?.value, IMEI);
  assert.equal(buyerView.canEdit, false);
  assert.equal(buyerView.canAnswer, false, 'not paid yet');
});

test('a VIN is saved in capitals; an empty value clears it before payment', async () => {
  const c = fakeClient('DRAFT');
  await setItemIdentity(c, 'seller', { agreementId: 'd1', kind: 'VIN', value: '1hgcm82633a004352' }, NOW);
  assert.equal(c.rows.get('d1').value, VIN);
  const cleared = await setItemIdentity(c, 'seller', { agreementId: 'd1', kind: 'VIN', value: '' }, NOW);
  assert.equal(cleared.identity, null);
  assert.equal(c.rows.has('d1'), false);
});

test('a bad number is refused with the plain message', async () => {
  const c = fakeClient('AWAITING_FUNDING');
  await assert.rejects(setItemIdentity(c, 'seller', { agreementId: 'd1', kind: 'IMEI', value: '490154203237519' }, NOW), (e: any) => e.message === `INVALID_IDENTITY|${IMEI_ERROR}`);
  await assert.rejects(setItemIdentity(c, 'seller', { agreementId: 'd1', kind: 'VIN', value: '1HGCM82633A00435O' }, NOW), (e: any) => e.message === `INVALID_IDENTITY|${VIN_ERROR}`);
  await assert.rejects(setItemIdentity(c, 'seller', { agreementId: 'd1', kind: 'SERIAL', value: '123' }, NOW), /INVALID_KIND/);
  assert.deepEqual(c.writes, []);
});

test('only the seller can write it', async () => {
  const c = fakeClient('AWAITING_FUNDING');
  await assert.rejects(setItemIdentity(c, 'buyer', { agreementId: 'd1', kind: 'IMEI', value: IMEI }, NOW), /ONLY_SELLER/);
  await assert.rejects(setItemIdentity(c, 'stranger', { agreementId: 'd1', kind: 'IMEI', value: IMEI }, NOW), /NOT_FOUND/);
  assert.deepEqual(c.writes, []);
});

test('once paid it is locked, even for the seller', async () => {
  for (const status of ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED', 'PROCESSING_RELEASE', 'RELEASED']) {
    const c = fakeClient(status, { kind: 'IMEI', value: IMEI, enteredById: 'seller', enteredAt: NOW });
    await assert.rejects(setItemIdentity(c, 'seller', { agreementId: 'd1', kind: 'IMEI', value: IMEI2 }, NOW), /IDENTITY_LOCKED/, status);
    await assert.rejects(setItemIdentity(c, 'seller', { agreementId: 'd1', kind: 'IMEI', value: '' }, NOW), /IDENTITY_LOCKED/, status);
    assert.deepEqual(c.writes, [], status);
    assert.equal(c.rows.get('d1').value, IMEI);
    assert.equal((await readItemIdentity(c, 'seller', { agreementId: 'd1' })).canEdit, false);
  }
});

test('the buyer answers Matches / Doesn’t match once paid; the seller and others cannot', async () => {
  const c = fakeClient('READY_FOR_RELEASE', { kind: 'IMEI', value: IMEI, enteredById: 'seller', enteredAt: NOW });
  assert.equal((await readItemIdentity(c, 'buyer', { agreementId: 'd1' })).canAnswer, true);
  const out = await answerItemIdentity(c, 'buyer', { agreementId: 'd1', matches: false }, NOW);
  assert.equal(out.identity?.buyerCheck, 'MISMATCH');
  assert.equal(c.rows.get('d1').value, IMEI, 'the number itself is untouched');
  await assert.rejects(answerItemIdentity(c, 'seller', { agreementId: 'd1', matches: true }, NOW), /ONLY_BUYER/);
  await assert.rejects(answerItemIdentity(c, 'stranger', { agreementId: 'd1', matches: true }, NOW), /NOT_FOUND/);
  const unpaid = fakeClient('AWAITING_FUNDING', { kind: 'IMEI', value: IMEI, enteredById: 'seller', enteredAt: NOW });
  await assert.rejects(answerItemIdentity(unpaid, 'buyer', { agreementId: 'd1', matches: true }, NOW), /NOT_ALLOWED/);
  await assert.rejects(answerItemIdentity(fakeClient('READY_FOR_RELEASE'), 'buyer', { agreementId: 'd1', matches: true }, NOW), /NOT_FOUND/);
});

test('someone outside the deal cannot read it; staff get the stored row', async () => {
  const c = fakeClient('FUNDED', { kind: 'VIN', value: VIN, enteredById: 'seller', enteredAt: NOW, buyerCheck: 'MATCHES', buyerCheckedAt: NOW });
  await assert.rejects(readItemIdentity(c, 'stranger', { agreementId: 'd1' }), /NOT_FOUND/);
  assert.equal((await readItemIdentity(c, 'seller', { agreementId: 'd1' })).identity?.value, VIN);
  const staff = await itemIdentityForStaff(c, 'd1');
  assert.equal(staff?.value, VIN);
  assert.equal(staff?.buyerCheck, 'MATCHES');
  assert.equal(await itemIdentityForStaff(fakeClient('FUNDED'), 'd1'), null);
});

test('no deal has no identity: nothing is shown and nothing can be answered', async () => {
  const c = fakeClient('FUNDED');
  const v = await readItemIdentity(c, 'buyer', { agreementId: 'd1' });
  assert.equal(v.identity, null);
  assert.equal(v.canAnswer, false);
});

test('the model is server-only: staff reach it only through the checked gateway, customers not at all', () => {
  const src = readFileSync(new URL('../../data/models/item-identity.ts', import.meta.url), 'utf8');
  assert.match(src, /\.authorization\(serverOnly\)/);
  assert.doesNotMatch(src, /allow\.groups?\(/);
  assert.doesNotMatch(src, /allow\.(authenticated|guest|publicApiKey|owner|ownerDefinedIn|ownersDefinedIn)\(/);
});

test('an IMEI/VIN mismatch report is routed like any other problem, with a hint to compare the number', async () => {
  const { disputeTriage } = await import('./dispute-triage');
  const t = disputeTriage('identity_mismatch', 5000, false, null);
  assert.equal(t.priority, 'NORMAL');
  assert.match(t.evidence, /IMEI or VIN/);
});
