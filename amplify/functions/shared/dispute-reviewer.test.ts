import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { disputeForParty, reviewerShortName } from './dispute-reviewer';

test('the parties see the reviewer as first name and last initial only', () => {
  assert.equal(reviewerShortName('Funmi Adebayo'), 'Funmi A.');
  assert.equal(reviewerShortName('  funmi  grace  adebayo '), 'funmi A.');
  assert.equal(reviewerShortName('Funmi'), 'Funmi');
  assert.equal(reviewerShortName(''), null);
  assert.equal(reviewerShortName(null), null);
});

test('a dispute sent to a party never carries the staff id or full name', () => {
  const out = disputeForParty({ id: 'x', status: 'OPEN', assigneeId: 'staff-1', assigneeName: 'Funmi Adebayo' });
  assert.deepEqual(out, { id: 'x', status: 'OPEN', reviewerName: 'Funmi A.' });
  assert.equal(disputeForParty({ id: 'y' }).reviewerName, null);
});

test('the staff id and full name are readable by staff only; the parties ask dispute-action for the short name', () => {
  const model = readFileSync(new URL('../../data/models/dispute.ts', import.meta.url), 'utf8');
  assert.match(model, /assigneeId: a\.id\(\)\.authorization\(allow => \[allow\.groups\(\['ADMIN'\]\)/);
  assert.match(model, /assigneeName: a\.string\(\)\.authorization\(allow => \[allow\.groups\(\['ADMIN'\]\)/);
  const action = readFileSync(new URL('../dispute-action/handler.ts', import.meta.url), 'utf8');
  assert.match(action, /action === 'reviewer'\) return JSON\.stringify\(\{ reviewerName: disputeForParty/);
  assert.doesNotMatch(action, /JSON\.stringify\(existing\.data\)/, 'no raw dispute record goes back to a party');
});
