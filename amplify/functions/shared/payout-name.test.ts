import test from 'node:test';
import assert from 'node:assert/strict';
import { bankNameToCheck, destinationName, payoutNameVerdict, SANDBOX_BANK_NAME } from './payout-name';

const seller = { legalFirstName: 'Adeola', legalLastName: 'Adegbaju', kycTier: 'NIN' };

test('on the sandbox the bank’s fixed answer gives way to the name saved with the account', () => {
  assert.equal(bankNameToCheck(SANDBOX_BANK_NAME, 'Adeola  Adegbaju ', 'sandbox'), 'Adeola  Adegbaju');
  assert.equal(bankNameToCheck('AJADI JACKSON', 'Adeola Adegbaju', 'sandbox'), 'Adeola Adegbaju');
  const saved = { accountName: 'Adeola  Adegbaju ', bankResolvedName: SANDBOX_BANK_NAME };
  assert.equal(payoutNameVerdict(seller, destinationName(saved, 'sandbox')).ok, true);
  // A saved name that is someone else's still fails on the sandbox.
  assert.equal(payoutNameVerdict(seller, destinationName({ accountName: 'Musa Bello', bankResolvedName: SANDBOX_BANK_NAME }, 'sandbox')).ok, false);
  // Nothing saved to fall back on: the bank's answer stands.
  assert.equal(bankNameToCheck(SANDBOX_BANK_NAME, '  ', 'sandbox'), SANDBOX_BANK_NAME);
  assert.equal(bankNameToCheck(SANDBOX_BANK_NAME, null, 'sandbox'), SANDBOX_BANK_NAME);
});

test('with real money the bank’s answer is always the one checked, whatever name was saved', () => {
  for (const env of ['prod', undefined, '', 'live', 'SANDBOX']) {
    assert.equal(bankNameToCheck(SANDBOX_BANK_NAME, 'Adeola Adegbaju', env as any), SANDBOX_BANK_NAME, String(env));
    assert.equal(payoutNameVerdict(seller, destinationName({ accountName: 'Adeola Adegbaju', bankResolvedName: SANDBOX_BANK_NAME }, env as any)).ok, false, String(env));
  }
});

test('on the sandbox any other bank answer is still checked as it is', () => {
  assert.equal(bankNameToCheck('Musa Bello', 'Adeola Adegbaju', 'sandbox'), 'Musa Bello');
  assert.equal(payoutNameVerdict(seller, destinationName({ accountName: 'Adeola Adegbaju', bankResolvedName: 'Musa Bello' }, 'sandbox')).ok, false);
});
