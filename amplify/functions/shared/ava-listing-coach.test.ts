import test from 'node:test';
import assert from 'node:assert/strict';
import { keepsToFacts, listingCoachTurn, withoutSalesTalk } from './ava-listing-coach';

const reply = (draft: string, question: string | null = null, chips: string[] = []) => async () => JSON.stringify({ draft, question, chips });

test('Ava rewrites the description and asks one question with answers to tap', async () => {
  const r = await listingCoachTurn({ title: 'Bone straight wig', description: 'soft human hair, 22 inches', category: 'physical_goods' },
    reply('Soft human hair bone straight wig, 22 inches long.', 'What colour is it?', ['Black', 'Brown', 'Blonde', 'Burgundy', 'Extra']));
  assert.deepEqual(r, { draft: 'Soft human hair bone straight wig, 22 inches long.', question: { text: 'What colour is it?', chips: ['Black', 'Brown', 'Blonde', 'Burgundy'] }, done: false, asked: 0 });
});

test('after five questions Ava stops asking, whatever the model says', async () => {
  const answers = [1, 2, 3, 4, 5].map(n => ({ question: `Question ${n}?`, answer: `answer ${n}` }));
  let left = -1;
  const r = await listingCoachTurn({ title: 'Wig', description: 'soft', answers }, async facts => { left = facts.questionsLeft; return JSON.stringify({ draft: 'A soft wig for everyday wear.', question: 'One more thing?', chips: ['Yes'] }); });
  assert.equal(left, 0);
  assert.deepEqual([r.question, r.done, r.asked], [null, true, 5]);
  // A sixth answer sent by a changed app is ignored.
  assert.equal((await listingCoachTurn({ title: 'Wig', answers: [...answers, { question: 'Question 6?', answer: 'x' }] }, reply('A wig.'))).asked, 5);
});

test('a draft that adds a number or a name the seller never gave is thrown away', async () => {
  const r = await listingCoachTurn({ title: 'iPhone 13', description: 'UK used, clean', draft: 'Clean UK used iPhone 13.' }, reply('Clean UK used iPhone 13 with 128GB storage.', 'How much storage does it have?', ['64GB', '128GB']));
  assert.equal(r.draft, 'Clean UK used iPhone 13.', 'the draft before it stands');
  assert.equal(r.question?.text, 'How much storage does it have?', 'the question is still asked');
  assert.equal(keepsToFacts('A clean iPhone 13 from Samsung.', 'iPhone 13 clean'), false);
  assert.equal(keepsToFacts('Clean UK used iPhone 13. Comes with a charger.', 'iPhone 13 UK used clean . charger'), true);
  assert.equal(keepsToFacts('It is 22 inches long.', 'wig 22 inches'), true);
});

test('sales talk the seller never used is taken out of the draft', async () => {
  const r = await listingCoachTurn({ title: 'Closure wig', description: 'nice wig', answers: [{ question: 'What colour is it?', answer: 'Black' }] },
    reply('This is a nice black closure wig. Perfect for a natural look and easy styling. Get yours today!'));
  assert.equal(r.draft, 'This is a nice black closure wig.');
  assert.equal(withoutSalesTalk('Soft wig. Great quality piece for anyone.', 'soft wig'), 'Soft wig.');
  assert.equal(withoutSalesTalk('Soft wig. Perfect for weddings.', 'soft wig, perfect for weddings'), 'Soft wig. Perfect for weddings.', 'the seller said it, so it stays');
  // Nothing but sales talk: the description the seller already had stands.
  const empty = await listingCoachTurn({ title: 'Closure wig', description: 'nice wig' }, reply('Get yours today! Perfect for you.'));
  assert.equal(empty.draft, 'nice wig');
});

test('a skipped question is not asked again, and its topic is kept from the facts', async () => {
  let sent: any;
  const answers = [{ question: 'What colour is it?', answer: null }, { question: 'Is it new or used?', answer: 'Brand new' }];
  const r = await listingCoachTurn({ title: 'Wig', description: 'soft', answers }, async facts => { sent = facts; return JSON.stringify({ draft: 'A soft, brand new wig.', question: 'What colour is it?', chips: ['Black'] }); });
  assert.deepEqual(sent.doNotAsk, ['What colour is it?', 'Is it new or used?']);
  assert.deepEqual(sent.answers, [{ question: 'Is it new or used?', answer: 'Brand new' }]);
  assert.equal(sent.questionsLeft, 3);
  assert.equal(r.question, null, 'a repeat of a skipped question is dropped');
  assert.equal(r.done, true);
});

test('coach still returns the seller’s text when AI is unavailable', async () => {
  const input = { title: 'Wig', description: 'Soft human hair. Call 08031234567' };
  const stop = { draft: 'Soft human hair. Call', question: null, done: true, asked: 0 };
  assert.deepEqual(await listingCoachTurn(input, async () => { throw new Error('AI_GLOBAL_LIMIT'); }), stop);
  assert.deepEqual(await listingCoachTurn(input, async () => 'I cannot help with that'), stop);
  assert.deepEqual(await listingCoachTurn(input, null), stop);
  await assert.rejects(listingCoachTurn({ title: ' ' }, reply('x')), /INVALID_LISTING/);
});

test('phone numbers and links never reach the model or the draft', async () => {
  let sent: any;
  const r = await listingCoachTurn({ title: 'Wig', description: 'soft, call 08031234567', answers: [{ question: 'Where do you sew it?', answer: 'my shop, 08039998888' }] },
    async facts => { sent = facts; return JSON.stringify({ draft: 'A soft wig. Order at www.kemi.com or 08031234567.', question: 'Visit www.x.com?', chips: ['wa.me/2348031234567', 'Yes'] }); });
  assert.ok(!JSON.stringify(sent).includes('0803'));
  assert.equal(r.draft, 'A soft wig. Order at or.');
  assert.deepEqual(r.question, { text: 'Visit', chips: ['Yes'] });
});
