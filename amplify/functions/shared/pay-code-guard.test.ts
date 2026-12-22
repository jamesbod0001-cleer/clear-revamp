import test from 'node:test';
import assert from 'node:assert/strict';
import { RULES } from './rules';
import {
  copiedFrom, needsSecondCheck, reportCounts, newProofCode, normalizePayCode, payCodeAmountAllowed, payCodeBand,
  payCodeFor, payCodeGuard, payCodeOpen, proofCodeFresh, stateAfterDecision, stateAfterReport, stateAfterTurnOn, validPayCode, validPhotoMark,
} from './pay-code-guard';

const ok = { idVerified: true, hasPayoutAccount: true, payoutInOwnName: true };

test('bands follow the score, and a seller with no completed deal is new', () => {
  assert.equal(payCodeBand({ trust: 30, completed: 9 }), 'AT_RISK');
  assert.equal(payCodeBand({ trust: 30, completed: 0 }), 'AT_RISK');
  assert.equal(payCodeBand({ trust: 50, completed: 0 }), 'NEW');
  assert.equal(payCodeBand({ trust: 45, completed: 2 }), 'BUILDING');
  assert.equal(payCodeBand({ trust: 60, completed: 2 }), 'GOOD');
  assert.equal(payCodeBand({ trust: 79, completed: 2 }), 'GOOD');
  assert.equal(payCodeBand({ trust: 80, completed: 2 }), 'EXCELLENT');
  assert.equal(payCodeBand({ trust: null, completed: null }), 'NEW', 'no score yet is not a low score');
  assert.equal(payCodeBand({ trust: null, completed: 3 }), 'BUILDING');
  assert.equal(payCodeBand({ trust: 0, completed: 3 }), 'AT_RISK');
});

test('a cheap item from a good seller goes live straight away', () => {
  const g = payCodeGuard({ ...ok, trust: 70, completed: 5, amount: 45_000, title: 'Wireless headphones' });
  assert.deepEqual(g.blockers, []);
  assert.equal(g.needsPhoto, false);
  assert.equal(g.needsReview, false);
  assert.equal(stateAfterTurnOn(g, false), 'LIVE');
});

test('above the photo price a live photo and a person’s look are needed', () => {
  const g = payCodeGuard({ ...ok, trust: 82, completed: 12, amount: RULES.payCodes.photoAbove + 1, title: 'Sofa set' });
  assert.equal(g.needsPhoto, true);
  assert.equal(g.needsReview, true);
  assert.equal(stateAfterTurnOn(g, false), 'PROOF');
  assert.equal(stateAfterTurnOn(g, true), 'REVIEW');
  assert.equal(payCodeGuard({ ...ok, trust: 82, completed: 12, amount: RULES.payCodes.photoAbove, title: 'Sofa set' }).needsPhoto, false);
});

test('a new verified seller opens a code under the cap with no photo or staff wait; often-copied items are still checked', () => {
  const g = payCodeGuard({ ...ok, trust: 50, completed: 0, amount: 10_000, title: 'Ankara fabric' });
  assert.equal(g.band, 'NEW');
  assert.equal(g.needsPhoto, false);
  assert.equal(g.needsReview, false);
  assert.equal(stateAfterTurnOn(g, false), 'LIVE');
  assert.equal(payCodeGuard({ ...ok, trust: 50, completed: 0, amount: 40_000, title: 'iPhone 11' }).needsReview, true);
  assert.deepEqual(payCodeGuard({ ...ok, idVerified: false, trust: 50, completed: 0, amount: 10_000, title: 'Ankara fabric' }).blockers, ['ID_NOT_VERIFIED']);
  assert.equal(g.maxPerBuyer, 50_000);
  assert.deepEqual(payCodeGuard({ ...ok, trust: 50, completed: 0, amount: 60_000, title: 'x' }).blockers, ['OVER_LIMIT']);
});

test('building sellers are always checked; excellent sellers have only the account limit', () => {
  assert.equal(payCodeGuard({ ...ok, trust: 50, completed: 3, amount: 20_000, title: 'Shoes' }).needsReview, true);
  assert.equal(payCodeGuard({ ...ok, trust: 90, completed: 30, amount: 5_000_000, title: 'Shoes' }).maxPerBuyer, null);
  assert.deepEqual(payCodeGuard({ ...ok, trust: 90, completed: 30, amount: 5_000_000, title: 'Shoes' }).blockers, []);
});

test('missing ID, payout account or a low score block the code', () => {
  assert.deepEqual(payCodeGuard({ idVerified: false, hasPayoutAccount: false, payoutInOwnName: false, trust: 30, completed: 1, amount: 1000 }).blockers,
    ['ID_NOT_VERIFIED', 'NO_PAYOUT_ACCOUNT', 'SCORE_TOO_LOW']);
  const g = payCodeGuard({ idVerified: true, hasPayoutAccount: true, payoutInOwnName: false, trust: 90, completed: 9, amount: 1000 });
  assert.deepEqual(g.blockers, ['PAYOUT_NOT_IN_NAME']);
  assert.equal(stateAfterTurnOn(g, true), 'SETUP');
});

test('electronics and cars always get a second check', () => {
  assert.equal(needsSecondCheck('iPhone 12, 128 GB'), true);
  assert.equal(needsSecondCheck('Generator 3.5kVA'), true);
  assert.equal(needsSecondCheck('Cartoon cake'), false);
  assert.equal(payCodeGuard({ ...ok, trust: 90, completed: 30, amount: 20_000, title: 'Samsung charger' }).needsReview, true);
});

test('open-amount links: the band caps what the buyer types', () => {
  const g = payCodeGuard({ ...ok, trust: 50, completed: 3, amount: null });
  assert.equal(g.needsPhoto, false);
  assert.equal(payCodeAmountAllowed(150_000, g.maxPerBuyer), true);
  assert.equal(payCodeAmountAllowed(150_001, g.maxPerBuyer), false);
  assert.equal(payCodeAmountAllowed(9_999_999, null), true);
  assert.equal(payCodeAmountAllowed(1, 0), false);
});

test('links made before pay codes stay open; reports pause at the threshold', () => {
  assert.equal(payCodeOpen(null), true);
  assert.equal(payCodeOpen('LIVE'), true);
  assert.equal(payCodeOpen('REVIEW'), false);
  assert.equal(stateAfterReport('LIVE', RULES.payCodes.reportsToPause - 1), null);
  assert.equal(stateAfterReport('LIVE', RULES.payCodes.reportsToPause), 'PAUSED');
  assert.equal(stateAfterReport(null, RULES.payCodes.reportsToPause), 'PAUSED');
  assert.equal(stateAfterReport('REJECTED', 9), null);
  assert.equal(stateAfterDecision('APPROVE'), 'LIVE');
  assert.equal(stateAfterDecision('NEW_PHOTO'), 'PROOF');
  assert.equal(stateAfterDecision('REJECT'), 'REJECTED');
});

test('proof codes are four unambiguous characters and expire', () => {
  let i = 0;
  const code = newProofCode(n => (i++ * 7) % n);
  assert.match(code, /^[A-HJ-NP-Z2-9]{4}$/);
  const now = Date.parse('2026-12-08T15:12:00Z');
  assert.equal(proofCodeFresh('2026-12-08T15:00:00Z', now), true);
  assert.equal(proofCodeFresh(new Date(now - RULES.payCodes.proofCodeMs - 1).toISOString(), now), false);
  assert.equal(proofCodeFresh(null, now), false);
  assert.equal(proofCodeFresh('2026-12-08T16:00:00Z', now), false);
});

test('pay codes are typed loosely and made from the title', () => {
  assert.equal(normalizePayCode(' head-45 '), 'HEAD45');
  assert.equal(validPayCode('HEAD45'), true);
  assert.equal(validPayCode('HEAD'), false);
  assert.equal(validPayCode('45HEAD'), false);
  assert.equal(payCodeFor('Wireless headphones', 45), 'HEAD45');
  assert.equal(payCodeFor('iPhone 12, 128 GB', 7), 'IPHO07');
  assert.equal(payCodeFor('Generator 3.5kVA', 123, 3), 'GENE123');
  assert.equal(payCodeFor('A', 3, 3), 'XX003');
  assert.equal(validPayCode(payCodeFor('Sofa', 99)), true);
});

test('a photo already marked by another seller is a copy', () => {
  assert.deepEqual(copiedFrom('me', [{ ownerId: 'me', linkId: 'l1' }, { ownerId: 'x', linkId: 'l2' }, { ownerId: 'x', linkId: 'l2' }]), ['l2']);
  assert.deepEqual(copiedFrom('me', []), []);
  assert.equal(validPhotoMark('0f0f0f0f0f0f0f0f'), true);
  assert.equal(validPhotoMark('0000000000000000'), false);
  assert.equal(validPhotoMark('XYZ'), false);
});


test('only a signed-in buyer\'s first report on a code counts toward pausing it', () => {
  assert.equal(reportCounts({ reporterId: 'buyer-1', ownerId: 'seller', firstFromReporter: true }), true);
  assert.equal(reportCounts({ reporterId: 'buyer-1', ownerId: 'seller', firstFromReporter: false }), false, 'the same buyer again');
  assert.equal(reportCounts({ reporterId: null, ownerId: 'seller', firstFromReporter: true }), false, 'not signed in');
  assert.equal(reportCounts({ reporterId: 'seller', ownerId: 'seller', firstFromReporter: true }), false, 'the seller');
});
