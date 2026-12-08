import { test } from 'node:test';
import assert from 'node:assert/strict';
import { complaintReference, fileComplaint, readComplaint } from './complaint';

const fakeClient = (deals: any[]) => {
  const created: any[] = [];
  return {
    created,
    models: {
      Agreement: { listAgreementByShortCode: async ({ shortCode }: any) => ({ data: deals.filter(d => d.shortCode === shortCode) }) },
      ExceptionCase: { create: async (row: any) => { created.push(row); return { data: row, errors: undefined }; } },
    },
  };
};

test('a complaint needs a topic and a few words; the deal code is optional and tidied', () => {
  assert.throws(() => readComplaint({ topic: 'NOPE', text: 'Something went wrong here' }), /INVALID_TOPIC/);
  assert.throws(() => readComplaint({ topic: 'STAFF', text: 'short' }), /INVALID_TEXT/);
  assert.throws(() => readComplaint({ topic: 'STAFF', text: 'Something went wrong here', dealCode: 'bad code!' }), /INVALID_DEAL_CODE/);
  assert.deepEqual(readComplaint({ topic: 'FEE_OR_REFUND', text: '  My refund was short by 500  ', dealCode: '#2ld5v' }),
    { topic: 'FEE_OR_REFUND', text: 'My refund was short by 500', dealCode: '2LD5V' });
  assert.equal(readComplaint({ topic: 'OTHER', text: 'Something went wrong here', dealCode: '' }).dealCode, null);
});

test('the complaint number is short and readable', () => {
  assert.equal(complaintReference('7f3k2q9z-0000'), 'CMP-7F3K2Q');
});

test('a complaint becomes a staff case, tied to the deal only when the person is on it', async () => {
  const client = fakeClient([{ id: 'deal-1', shortCode: '2LD5V', senderId: 'me', recipientId: 'them' }, { id: 'deal-2', shortCode: 'OTHER1', senderId: 'x', recipientId: 'y' }]);
  const mine = await fileComplaint(client, 'me', { topic: 'STAFF', text: 'The agent was rude to me on the phone', dealCode: '2LD5V' });
  assert.equal(mine.agreementId, 'deal-1');
  assert.match(mine.reference, /^CMP-[A-Z0-9]{6}$/);
  assert.equal(client.created[0].kind, 'OTHER');
  assert.equal(client.created[0].severity, 'HIGH', 'a complaint about staff is picked up by someone else');
  assert.equal(client.created[0].userId, 'me');
  assert.match(client.created[0].summary, new RegExp(mine.reference));

  const notMine = await fileComplaint(client, 'me', { topic: 'FEE_OR_REFUND', text: 'The fee was more than I expected', dealCode: 'OTHER1' });
  assert.equal(notMine.agreementId, null, 'a deal the person is not on is never linked');
  assert.equal(client.created[1].severity, 'MEDIUM');
  assert.match(client.created[1].summary, /not one of theirs/);
});
