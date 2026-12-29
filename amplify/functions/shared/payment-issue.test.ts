import assert from 'node:assert/strict';
import test from 'node:test';
import { answerPayer, chargePayerName, fundingGap, nameCheckIssue, overpaidIssue, parsePaymentIssue, payerNameVerdict, paymentIssueView, reversedIssue, underpaidIssue } from './payment-issue';
import { expectedCollection, flagFundingIssues, flagRejectedFunding } from './collection-refresh';
import { RULES } from './rules';

const H = 3_600_000;
const at = Date.parse('2026-12-08T10:51:00Z');

test('the gap between what arrived and what was needed is worked out to the kobo', () => {
  assert.deepEqual(fundingGap(459_000, 459_000), { kind: 'EXACT', difference: 0 });
  assert.deepEqual(fundingGap(450_000, 459_000), { kind: 'SHORT', difference: 9_000 });
  assert.deepEqual(fundingGap(500_000, 459_000), { kind: 'OVER', difference: 41_000 });
  assert.deepEqual(fundingGap(0.1 + 0.2, 0.3), { kind: 'EXACT', difference: 0 });
});

test('an underpaid transfer is held until the top-up deadline', () => {
  const issue = underpaidIssue(450_000, 459_000, 'NGN', at, 'c1');
  assert.equal(issue.kind, 'UNDERPAID');
  assert.equal(Date.parse(issue.deadline!) - at, RULES.paymentIssues.underpaidTopUpMs);
  assert.equal(RULES.paymentIssues.underpaidTopUpMs, 48 * H);
});

test('only real extra money counts as overpaid', () => {
  assert.equal(overpaidIssue(459_000, 459_000, 'NGN', at), null);
  assert.equal(overpaidIssue(459_000.5, 459_000, 'NGN', at), null, 'under a naira is rounding');
  assert.equal(overpaidIssue(450_000, 459_000, 'NGN', at), null);
  const over = overpaidIssue(500_000, 459_000, 'NGN', at, 'c2');
  assert.equal(over?.kind, 'OVERPAID');
  assert.equal(over?.state, 'REFUNDING');
});

test('a reversed card payment gives the buyer a day to pay again', () => {
  const issue = reversedIssue(450_000, 450_000, 'NGN', at, 'c3');
  assert.equal(Date.parse(issue.deadline!) - at, RULES.paymentIssues.reversalRepayMs);
});

test('the sender name is read from either provider form, and a missing name is never a mismatch', () => {
  assert.equal(chargePayerName({ meta: { originatorname: 'CHIOMA ADEYEMI' } }), 'CHIOMA ADEYEMI');
  assert.equal(chargePayerName({ payment_method_details: { bank_transfer: { originator_name: 'Tunde Adeyemi' } } }), 'Tunde Adeyemi');
  assert.equal(chargePayerName({ meta: {} }), null);
  assert.equal(payerNameVerdict(null, ['Tunde Adeyemi']), 'UNKNOWN');
  assert.equal(payerNameVerdict('CHIOMA ADEYEMI', []), 'UNKNOWN');
  assert.equal(payerNameVerdict('ADEYEMI TUNDE', ['Tunde Adeyemi']), 'MATCH', 'banks reorder names');
  assert.equal(payerNameVerdict('CHIOMA ADEYEMI', ['Tunde Adeyemi']), 'MISMATCH');
});

test('the buyer answers a name check once; an unknown sender is refunded', () => {
  const issue = nameCheckIssue(459_000, 459_000, 'NGN', at, 'CHIOMA ADEYEMI', 'c4');
  assert.equal(answerPayer(issue, 'FAMILY').state, 'RESOLVED');
  assert.equal(answerPayer(issue, 'BUSINESS').state, 'RESOLVED');
  assert.equal(answerPayer(issue, 'UNKNOWN').state, 'REFUNDING');
  assert.throws(() => answerPayer(issue, 'SOMEONE'), /INVALID_ANSWER/);
  assert.throws(() => answerPayer(answerPayer(issue, 'FAMILY'), 'UNKNOWN'), /ALREADY_ANSWERED/);
  assert.throws(() => answerPayer(underpaidIssue(1, 2, 'NGN', at), 'FAMILY'), /NOT_A_NAME_CHECK/);
});

test('the seller never sees the name on the buyer’s bank account, and a top-up is not offered yet', () => {
  const issue = nameCheckIssue(459_000, 459_000, 'NGN', at, 'CHIOMA ADEYEMI', 'c4');
  const raw = JSON.stringify(issue);
  assert.equal(paymentIssueView(parsePaymentIssue(raw), 'BUYER', at).payerName, 'CHIOMA ADEYEMI');
  assert.equal(paymentIssueView(parsePaymentIssue(raw), 'SELLER', at).payerName, null);
  const under = paymentIssueView(underpaidIssue(450_000, 459_000, 'NGN', at), 'BUYER', at + 49 * H);
  assert.equal(under.difference, 9_000);
  assert.equal(under.deadlinePassed, true);
  assert.equal(under.topUpOpen, false);
  assert.deepEqual(paymentIssueView(null, 'BUYER', at), { found: false });
  assert.equal(parsePaymentIssue('{"kind":"OTHER"}'), null);
  assert.equal(parsePaymentIssue('not json'), null);
});

/** A data client that keeps what it is given. */
function fakeClient(buyer = { firstName: 'Tunde', lastName: 'Adeyemi' }) {
  const rows: Record<string, Map<string, any>> = { Agreement: new Map(), ExceptionCase: new Map(), Activity: new Map(), User: new Map([['b1', { id: 'b1', ...buyer }]]) };
  const model = (name: string) => ({
    get: async ({ id }: any) => ({ data: rows[name].get(id) ?? null }),
    create: async (item: any) => { const id = item.id ?? `${name}-${rows[name].size + 1}`; rows[name].set(id, { ...item, id }); return { data: { ...item, id } }; },
    update: async (item: any) => { rows[name].set(item.id, { ...(rows[name].get(item.id) ?? {}), ...item }); return { data: rows[name].get(item.id) }; },
  });
  return { rows, models: { Agreement: model('Agreement'), ExceptionCase: model('ExceptionCase'), Activity: model('Activity'), User: model('User') } };
}

const deal = { id: 'ag1', amount: 450_000, currency: 'NGN', status: 'AWAITING_FUNDING', feeBearer: 'SENDER', senderId: 'b1', recipientId: 's1' };

test('extra money on a funded deal opens one refund case and is shown on the deal', async () => {
  const client = fakeClient();
  client.rows.Agreement.set('ag1', { ...deal, status: 'FUNDED' });
  const needed = expectedCollection(deal, { amount: 500_000 });
  assert.ok(needed > deal.amount, 'the buyer total includes the fee');
  await flagFundingIssues(client, { ...deal, status: 'FUNDED' }, { id: 'c9', amount: 500_000, currency: 'NGN' }, needed);
  const saved = parsePaymentIssue(client.rows.Agreement.get('ag1').paymentIssue);
  assert.equal(saved?.kind, 'OVERPAID');
  assert.ok(client.rows.ExceptionCase.has('OVERPAID-c9'));
});

test('an exact payment from the buyer’s own account raises nothing', async () => {
  const client = fakeClient();
  client.rows.Agreement.set('ag1', { ...deal, status: 'FUNDED' });
  const needed = expectedCollection(deal, {});
  await flagFundingIssues(client, { ...deal, status: 'FUNDED' }, { id: 'c10', amount: needed, currency: 'NGN', meta: { originatorname: 'ADEYEMI TUNDE' } }, needed);
  assert.equal(client.rows.Agreement.get('ag1').paymentIssue, undefined);
  assert.equal(client.rows.ExceptionCase.size, 0);
});

test('a transfer from another name holds the payout for a check', async () => {
  const client = fakeClient();
  client.rows.Agreement.set('ag1', { ...deal, status: 'FUNDED' });
  const needed = expectedCollection(deal, {});
  await flagFundingIssues(client, { ...deal, status: 'FUNDED' }, { id: 'c11', amount: needed, currency: 'NGN', meta: { originatorname: 'CHIOMA ADEYEMI' } }, needed);
  const a = client.rows.Agreement.get('ag1');
  assert.equal(parsePaymentIssue(a.paymentIssue)?.kind, 'NAME_CHECK');
  assert.equal(a.payoutHold, true);
  assert.equal(a.payoutHoldReason, 'PAYER_NAME_CHECK');
  assert.equal(client.rows.ExceptionCase.get('PAYER-NAME-c11')?.kind, 'NAME_MISMATCH');
});

test('an underpaid transfer is recorded on the deal with its top-up deadline, and a repeat keeps the first deadline', async () => {
  const client = fakeClient();
  client.rows.Agreement.set('ag1', { ...deal });
  await flagRejectedFunding(client, deal, { id: 'c12', amount: 450_000, currency: 'NGN' }, 'UNDERPAID');
  const first = parsePaymentIssue(client.rows.Agreement.get('ag1').paymentIssue);
  assert.equal(first?.kind, 'UNDERPAID');
  assert.equal(first?.received, 450_000);
  await flagRejectedFunding(client, client.rows.Agreement.get('ag1'), { id: 'c12', amount: 450_000, currency: 'NGN' }, 'UNDERPAID');
  assert.equal(parsePaymentIssue(client.rows.Agreement.get('ag1').paymentIssue)?.deadline, first?.deadline);
  assert.ok(client.rows.ExceptionCase.has('FUNDING-REJECTED-c12'));
});

test('a re-check never puts back a name-check hold the buyer already cleared', async () => {
  const client = fakeClient();
  client.rows.Agreement.set('ag1', { ...deal, status: 'FUNDED' });
  const needed = expectedCollection(deal, {});
  const charge = { id: 'c12', amount: needed, currency: 'NGN', meta: { originatorname: 'CHIOMA ADEYEMI' } };
  await flagFundingIssues(client, { ...deal, status: 'FUNDED' }, charge, needed);
  // The buyer said it was family: the hold lifted and the case closed.
  client.rows.Agreement.set('ag1', { ...client.rows.Agreement.get('ag1'), payoutHold: false, payoutHoldReason: null });
  client.rows.ExceptionCase.set('PAYER-NAME-c12', { ...client.rows.ExceptionCase.get('PAYER-NAME-c12'), status: 'RESOLVED' });
  await flagFundingIssues(client, { ...client.rows.Agreement.get('ag1') }, charge, needed);
  assert.equal(client.rows.Agreement.get('ag1').payoutHold, false);
  assert.equal(client.rows.ExceptionCase.get('PAYER-NAME-c12').status, 'RESOLVED');
});
