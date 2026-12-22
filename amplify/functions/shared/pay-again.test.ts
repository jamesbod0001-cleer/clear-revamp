import assert from 'node:assert/strict';
import test from 'node:test';
import { payAgain, repeatInvite } from './pay-again';
import { RULES } from './rules';

/** Deals d1…dN bought by `buyer`; seller of each, disputes and blocks as given. */
function client(o: { deals?: Record<string, any>; users?: Record<string, any>; disputed?: string[]; blocks?: string[] } = {}) {
  const deals: Record<string, any> = o.deals ?? {
    d1: { id: 'd1', senderId: 'buyer', recipientId: 'bisi', status: 'RELEASED' },
    d2: { id: 'd2', senderId: 'buyer', recipientId: 'ngozi', status: 'RELEASED' },
    d3: { id: 'd3', senderId: 'buyer', recipientId: 'bisi', status: 'RELEASED' },
    d4: { id: 'd4', senderId: 'buyer', recipientId: 'ada', status: 'RELEASED' },
    d5: { id: 'd5', senderId: 'buyer', recipientId: 'emeka', status: 'RELEASED' },
  };
  const users: Record<string, any> = {
    bisi: { id: 'bisi', firstName: 'Bisi', lastName: 'Lawal', phoneNumber: '+2348030000001', accountStatus: 'ACTIVE' },
    ngozi: { id: 'ngozi', firstName: 'Ngozi', lastName: 'Eze', phoneNumber: '+2348030000002', accountStatus: 'ACTIVE' },
    ada: { id: 'ada', firstName: 'Adaobi', lastName: 'Nwosu', phoneNumber: '+2348030000003', accountStatus: 'ACTIVE' },
    emeka: { id: 'emeka', firstName: 'Emeka', lastName: 'Obi', phoneNumber: '+2348030000004', accountStatus: 'ACTIVE' },
    ...o.users,
  };
  return { models: {
    Agreement: { get: async ({ id }: any) => ({ data: deals[id] ?? null }) },
    Dispute: { disputesByAgreementId: async ({ agreementId }: any) => ({ data: (o.disputed ?? []).includes(agreementId) ? [{ id: 'x' }] : [] }) },
    UserBlock: { get: async ({ id }: any) => ({ data: (o.blocks ?? []).includes(id) ? { id } : null }) },
    User: { get: async ({ id }: any) => ({ data: users[id] ?? null }) },
  } };
}

test('Pay again: different people from deals that finished cleanly, newest first, names and initials only', async () => {
  const r = await payAgain(client(), 'buyer', { agreementIds: ['d1', 'd2', 'd3', 'd4', 'd5'] });
  assert.equal(RULES.comeBack.payAgainShown, 3);
  assert.deepEqual(r.people, [
    { agreementId: 'd1', name: 'Bisi', initials: 'BL' },
    { agreementId: 'd2', name: 'Ngozi', initials: 'NE' },
    { agreementId: 'd4', name: 'Adaobi', initials: 'AN' },
  ]);
  assert.doesNotMatch(JSON.stringify(r), /\+234/, 'never a phone number');
});

test('Pay again leaves out a dispute, a block either way, an unfinished deal, someone else’s deal and a closed account', async () => {
  const deals = {
    d1: { id: 'd1', senderId: 'buyer', recipientId: 'bisi', status: 'RELEASED' },
    d2: { id: 'd2', senderId: 'buyer', recipientId: 'ngozi', status: 'RELEASED' },
    d3: { id: 'd3', senderId: 'buyer', recipientId: 'ada', status: 'FUNDED' },
    d4: { id: 'd4', senderId: 'someone', recipientId: 'emeka', status: 'RELEASED' },
    d5: { id: 'd5', senderId: 'buyer', recipientId: 'emeka', status: 'RELEASED' },
  };
  const r = await payAgain(client({ deals, disputed: ['d1'], blocks: ['ngozi_buyer'], users: { emeka: { id: 'emeka', firstName: 'Emeka', lastName: 'Obi', phoneNumber: '+2348030000004', accountStatus: 'FROZEN' } } }),
    'buyer', { agreementIds: ['d1', 'd2', 'd3', 'd4', 'd5', '../x', 7] });
  assert.deepEqual(r.people, []);
});

test('a repeat deal goes to the number Cleer holds, and only for a deal the buyer may repeat', async () => {
  assert.equal(await repeatInvite(client(), 'buyer', 'd2'), '+2348030000002');
  await assert.rejects(repeatInvite(client(), 'stranger', 'd2'), /REPEAT_NOT_ALLOWED/);
  await assert.rejects(repeatInvite(client({ disputed: ['d2'] }), 'buyer', 'd2'), /REPEAT_NOT_ALLOWED/);
  await assert.rejects(repeatInvite(client({ blocks: ['buyer_ngozi'] }), 'buyer', 'd2'), /REPEAT_NOT_ALLOWED/);
  await assert.rejects(repeatInvite(client(), 'buyer', 'nope'), /REPEAT_NOT_ALLOWED/);
});
