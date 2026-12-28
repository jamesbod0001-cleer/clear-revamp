import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildDraft, BANK_DEAL_ACCEPT_MS } from './agreement-create';

const base = {
  initiatorRole: 'SENDER', amount: 50000, disbursementType: 'ONE_TIME', category: 'goods',
  description: 'Phone case', recipientAccountNumber: '0123456789', recipientBankCode: '058',
};
const now = Date.UTC(2026, 10, 28);

test('bank deal accept window is 48 hours', () => {
  assert.equal(BANK_DEAL_ACCEPT_MS, 48 * 3600 * 1000);
});

test('a bank deal needs the name the lookup returned', () => {
  const r = buildDraft({ ...base, payoutLocked: true }, undefined, 'buyer1', now);
  assert.deepEqual(r, { refusal: 'INVALID_BANK_DEAL' });
});

test('a bank deal cannot name a recipient up front: an id sent by the app is never stored', () => {
  const r = buildDraft({ ...base, payoutLocked: true, expectedRecipientName: 'Ada Obi', recipientId: 'someone' }, undefined, 'buyer1', now) as any;
  assert.equal('recipientId' in r.draft, false);
  assert.deepEqual(r.draft.participants, ['buyer1']);
});

test('a valid bank deal keeps the account and the checked name', () => {
  const r = buildDraft({ ...base, payoutLocked: true, expectedRecipientName: '  Ada Obi  ' }, undefined, 'buyer1', now) as any;
  assert.equal(r.draft.payoutLocked, true);
  assert.equal(r.draft.expectedRecipientName, 'Ada Obi');
  assert.equal(r.draft.recipientAccountNumber, '0123456789');
  assert.equal(r.publishTo, 'AWAITING_RECIPIENT');
});

test('ordinary deals are unchanged', () => {
  const r = buildDraft({ ...base, recipientAccountNumber: undefined, recipientBankCode: undefined }, undefined, 'buyer1', now) as any;
  assert.equal(r.refusal, 'PAYOUT_REQUIRED');
});
