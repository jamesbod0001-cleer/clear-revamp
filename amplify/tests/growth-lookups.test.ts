import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';

/** list() behaves like the real table scan: the limit caps rows read before the filter, and the rest come on later pages. */
class ScanDb extends FakeDb {
  model(name: string) {
    const base = super.model(name);
    const list = async (args: Record<string, any> = {}) => {
      const from = Number(args.nextToken ?? 0), size = Math.min(args.limit ?? 100, 100);
      const matching = new Set((await base.list({ filter: args.filter })).data);
      const all = this.rows(name);
      return { data: all.slice(from, from + size).filter((r) => matching.has(r)), nextToken: from + size < all.length ? String(from + size) : null };
    };
    return new Proxy(base, { get: (target, prop: string) => prop === 'list' ? list : target[prop] });
  }
}

const db = new ScanDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/growth-action/handler');
const call = async (action: string, payload: Record<string, unknown> = {}, sub = 'me') =>
  JSON.parse(await handler({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } } as any, {} as any, () => {}) as string);
const crowd = (table: string, count: number, row: (i: number) => Record<string, unknown>) => { for (let i = 0; i < count; i++) db.seed(table, row(i)); };

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'me', firstName: 'Ada', lastName: 'Obi', identityId: 'eu-west-1:me' });
  db.seed('User', { id: 'other', firstName: 'Bola', lastName: 'Ade' });
});

test('rewards can be withdrawn when the payout account is not among the first rows of the table', async () => {
  const flw = installFlutterwave();
  flw.accountName = 'ADA OBI';
  db.seed('User', { ...db.table('User').get('me'), referralBalance: 1500, isPhoneVerified: true, kycTier: 'NIN', accountStatus: 'ACTIVE', legalFirstName: 'Ada', legalLastName: 'Obi' });
  crowd('PayoutDestination', 250, (i) => ({ userId: `u${i}`, accountNumber: String(1000000000 + i), bankCode: '058', accountName: 'Someone Else', bankName: 'Bank' }));
  db.seed('PayoutDestination', { userId: 'me', accountNumber: '0123456789', bankCode: '044', accountName: 'Ada Obi', bankName: 'Access' });
  const withdrawn = await call('withdrawReferral');
  assert.equal(withdrawn.bankName, 'Access');
  assert.match(withdrawn.message, /sent to your bank account\. ₦\d+ bank transfer charge taken\./);
  assert.equal(flw.transfers.length, 1);
  assert.equal(flw.transfers[0].payment_instruction.recipient.bank.account_number, '0123456789');
});

test('the chat a customer already has is found in a large table, and no duplicate is started', async () => {
  crowd('SupportThread', 250, (i) => ({ id: `x${i}`, userId: `u${i}`, status: 'AI', participants: [`u${i}`], createdAt: '2026-11-01T00:00:00.000Z' }));
  db.seed('SupportThread', { id: 'mine', userId: 'me', status: 'WAITING_HUMAN', participants: ['me'], createdAt: '2026-11-20T00:00:00.000Z' });
  db.seed('SupportMessage', { id: 'm1', threadId: 'mine', sender: 'USER', text: 'Help', participants: ['me'], createdAt: '2026-11-20T00:00:01.000Z' });
  const opened = await call('supportThread');
  assert.equal(opened.thread.id, 'mine');
  assert.equal(opened.messages.length, 1);
  assert.equal(db.rows('SupportThread').length, 251);
});

test('in-app chat never opens the WhatsApp conversation', async () => {
  db.seed('SupportThread', { id: 'wa_1', userId: 'me', status: 'AI', channel: 'WHATSAPP', participants: [], createdAt: '2026-11-25T00:00:00.000Z' });
  const opened = await call('supportThread');
  assert.notEqual(opened.thread.id, 'wa_1');
  assert.deepEqual(opened.thread.participants, ['me']);
  assert.deepEqual(await call('supportArchive'), { archived: true });
  assert.equal(db.table('SupportThread').get('wa_1')!.archivedAt, undefined);
  await assert.rejects(call('supportSend', { threadId: 'wa_1', text: 'hello' }), /NOT_FOUND/);
  await assert.rejects(call('supportEscalate', { threadId: 'wa_1' }), /NOT_FOUND/);
});

test('a chat staff answered and resolved is still shown, and writing in it reopens it', async () => {
  db.seed('SupportThread', { id: 'done', userId: 'me', status: 'RESOLVED', participants: ['me'], createdAt: '2026-11-20T00:00:00.000Z' });
  db.seed('SupportMessage', { id: 'm1', threadId: 'done', sender: 'ADMIN', senderName: 'Tola', text: 'Your payout was sent today.', participants: ['me'], createdAt: '2026-11-20T00:05:00.000Z' });
  const opened = await call('supportThread');
  assert.equal(opened.thread.id, 'done');
  assert.equal(opened.messages[0].text, 'Your payout was sent today.');
  assert.equal(db.rows('SupportThread').length, 1);
  assert.deepEqual(await call('supportArchive'), { archived: false });
  await call('supportSend', { threadId: 'done', text: 'It has not arrived' });
  assert.equal(db.table('SupportThread').get('done')!.status, 'WAITING_HUMAN');
});

test('a photo sent to Ava goes to the staff queue and the customer is told', async () => {
  db.seed('SupportThread', { id: 't', userId: 'me', status: 'AI', participants: ['me'], createdAt: '2026-11-20T00:00:00.000Z' });
  await call('supportSend', { threadId: 't', text: 'hello' });
  assert.equal(db.table('SupportThread').get('t')!.status, 'AI');
  await call('supportSend', { threadId: 't', text: '[photo]', attachmentKey: 'deliveries/eu-west-1:me/support/a.jpg' });
  assert.equal(db.table('SupportThread').get('t')!.status, 'WAITING_HUMAN');
  const system = db.rows('SupportMessage').filter(m => m.sender === 'SYSTEM');
  assert.equal(system.length, 1);
  assert.match(system[0].text, /team member will look at it/);
});

test('mark all read clears every unread notification of this person, however many others exist', async () => {
  crowd('Activity', 700, (i) => ({ id: `o${i}`, userId: 'other', heading: 'x', isRead: false }));
  crowd('Activity', 60, (i) => ({ id: `m${i}`, userId: 'me', heading: 'x', isRead: false }));
  db.seed('Activity', { id: 'read', userId: 'me', heading: 'x', isRead: true });
  assert.deepEqual(await call('markActivitiesRead'), { ok: true, count: 60 });
  assert.equal(db.rows('Activity').filter(a => a.userId === 'me' && !a.isRead).length, 0);
  assert.equal(db.rows('Activity').filter(a => a.userId === 'other' && !a.isRead).length, 700);
});

test('a receipt shows when and how the buyer paid, and what the seller actually receives', async () => {
  db.seed('Agreement', { id: 'a', shortCode: 'ABCD', description: 'Shoes', senderId: 'other', recipientId: 'me', participants: ['other', 'me'], status: 'FUNDED',
    amount: 12000, deliveryFee: 2000, feeBearer: 'RECIPIENT', createdAt: '2026-11-01T00:00:00.000Z', fundedAt: '2026-11-03T10:00:00.000Z' });
  crowd('Transaction', 150, (i) => ({ id: `t${i}`, agreementId: `z${i}`, status: 'SUCCESSFUL', amount: 1, createdAt: '2026-11-01T00:00:00.000Z' }));
  db.seed('Transaction', { id: 'charge', agreementId: 'a', owner: 'other', status: 'SUCCESSFUL', amount: 12000, paymentMethodType: 'BANK_TRANSFER', createdAt: '2026-11-03T09:58:00.000Z' });
  const seller = await call('receipt', { agreementId: 'a' });
  assert.equal(seller.fundedAt, '2026-11-03T10:00:00.000Z');
  assert.equal(seller.paidWith, 'Bank transfer');
  assert.equal(seller.itemAmount, 10000);
  assert.equal(seller.deliveryFee, 2000);
  assert.equal(seller.total, 10000 - seller.gatewayFee);
  const buyer = await call('receipt', { agreementId: 'a' }, 'other');
  assert.equal(buyer.total, 12000);
  assert.equal(buyer.paidWith, 'Bank transfer');
});

test('a seller\'s receipt total is what was really paid out once the deal has ended, and nothing on a cancelled deal', async () => {
  const deal = (id: string, status: string) => db.seed('Agreement', { id, shortCode: id.toUpperCase(), description: 'Shoes', senderId: 'other', recipientId: 'me',
    participants: ['other', 'me'], status, amount: 10000, feeBearer: 'RECIPIENT', createdAt: '2026-11-01T00:00:00.000Z', fundedAt: '2026-11-03T10:00:00.000Z' });
  deal('c', 'CANCELLED'); deal('r', 'RELEASED'); deal('p', 'RELEASED');
  crowd('Payout', 150, (i) => ({ id: `x${i}`, agreementId: `z${i}`, status: 'SUCCESSFUL', amount: 1 }));
  // A split payout: this seller's share, a collaborator's share, and a first attempt that failed.
  db.seed('Payout', { id: 'r1', agreementId: 'r', status: 'SUCCESSFUL', amount: 6000 });
  db.seed('Payout', { id: 'r2', agreementId: 'r', payeeId: 'helper', status: 'SUCCESSFUL', amount: 3800 });
  db.seed('Payout', { id: 'r3', agreementId: 'r', status: 'FAILED', amount: 6000 });
  db.seed('Payout', { id: 'p1', agreementId: 'p', status: 'PENDING', amount: 9000 });
  assert.equal((await call('receipt', { agreementId: 'c' })).total, 0);
  assert.equal((await call('receipt', { agreementId: 'r' })).total, 6000);
  // Still on its way to the bank: the expected figure, not zero.
  const pending = await call('receipt', { agreementId: 'p' });
  assert.equal(pending.total, 10000 - pending.gatewayFee);
  // The buyer's total is what they paid, whatever happened afterwards.
  assert.equal((await call('receipt', { agreementId: 'c' }, 'other')).total, 10000);
});

test('a statement lists the buyer\'s payment and the seller\'s payout from the real records', async () => {
  db.seed('Agreement', { id: 'a', shortCode: 'ABCD', description: 'Shoes', senderId: 'other', recipientId: 'me', participants: ['other', 'me'], amount: 5000, feeBearer: 'SENDER' });
  db.seed('Transaction', { id: 'charge', agreementId: 'a', owner: 'other', status: 'SUCCESSFUL', amount: 5000, createdAt: '2026-11-03T09:58:00.000Z' });
  db.seed('Payout', { id: 'p', agreementId: 'a', participants: ['other', 'me'], status: 'SUCCESSFUL', amount: 5000, recipientAccountNumber: '0123456789', createdAt: '2026-11-05T09:00:00.000Z', settledAt: '2026-11-05T09:10:00.000Z' });
  const seller = await call('statement', { month: '2026-11' });
  assert.deepEqual(seller.rows.map((r: any) => [r.title, r.amount]), [['Released to you', 5000]]);
  const buyer = await call('statement', { month: '2026-11' }, 'other');
  assert.deepEqual(buyer.rows.map((r: any) => [r.title, r.amount, r.fee]), [['Paid through Cleer', -5000, 100]]);
  assert.equal((await call('statement', { month: '2026-10' })).rows.length, 0);
});
