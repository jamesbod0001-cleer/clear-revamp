import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { DUAL_APPROVAL } from './admin-permissions';
import { INSURANCE_LEDGER, insuranceClaimProblem, insurancePayoutsToSend, isInsurancePayout, itemValue, queueInsurancePayout } from './insurance-payout';
import { payoutSendCost } from './rules';

const lost = (extra = {}): any => ({ id: 'ag1', shortCode: 'CLR-7Q2', amount: 452_500, deliveryFee: 2_500, currency: 'NGN', cancelReason: 'PARCEL_LOST',
  recipientId: 'bimbo', recipientAccountNumber: '0123456789', recipientBankCode: '058', ...extra });

test('a second admin must approve an insurance payout', () => {
  assert.ok(DUAL_APPROVAL.has('delivery.insurancePayout'));
});

test('only a lost parcel, up to the item’s value, with the courier’s reference and a payout account', () => {
  assert.equal(itemValue(lost()), 450_000);
  assert.equal(insuranceClaimProblem(lost(), 450_000, 'GIG-SETTLE-0091'), null);
  assert.match(insuranceClaimProblem(lost({ cancelReason: 'MUTUAL' }), 1000, 'GIG-1')!, /lost the parcel/);
  assert.match(insuranceClaimProblem(lost(), 450_001, 'GIG-SETTLE-0091')!, /more than the item’s value/);
  assert.match(insuranceClaimProblem(lost(), 0, 'GIG-SETTLE-0091')!, /amount/);
  assert.match(insuranceClaimProblem(lost(), 1000, ' ')!, /reference/);
  assert.match(insuranceClaimProblem(lost({ recipientAccountNumber: 'PENDING' }), 1000, 'GIG-1')!, /payout account/);
  assert.match(insuranceClaimProblem(null, 1000, 'GIG-1')!, /find/);
});

test('it is paid once, net of the bank charge, under its own ledger so the deal’s books are untouched', async () => {
  const db = new FakeDb();
  const client = db.client();
  const row: any = await queueInsurancePayout(client, lost(), 450_000, 'GIG-SETTLE-0091', 'staff-1');
  assert.equal(row.id, 'INSURE-ag1');
  assert.equal(row.agreementId, INSURANCE_LEDGER);
  assert.equal(row.payeeId, 'bimbo');
  assert.equal(row.fee, payoutSendCost(450_000));
  assert.equal(row.amount + row.fee, 450_000);
  assert.ok(isInsurancePayout(row));
  assert.ok(String(row.lastUpdatedBy).includes('GIG-SETTLE-0091'));
  await assert.rejects(queueInsurancePayout(client, lost(), 450_000, 'GIG-SETTLE-0091', 'staff-2'), /ALREADY_PAID/);
  assert.deepEqual((await insurancePayoutsToSend(client)).map(p => p.id), ['INSURE-ag1']);
  db.table('Payout').get('INSURE-ag1')!.flutterwaveId = 'fw-1';
  assert.equal((await insurancePayoutsToSend(client)).length, 0, 'once handed to the bank it is not sent again');
});
