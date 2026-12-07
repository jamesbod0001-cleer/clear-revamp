import test from 'node:test';
import assert from 'node:assert/strict';
import { identityNamesMatch, nameMatchScore, NAME_MATCH_AUTO, sameNameText } from './name-match';

test('a bank’s spelling of the same name passes: hyphen, joined words, one initial', () => {
  for (const bank of ['Omotoke Nun-Dada', 'omotoke nundada', 'omotoke N dada', 'DADA OMOTOKE NUN', 'Dada, Omotoke N.', 'Omotoke Grace Nun Dada']) {
    assert.equal(identityNamesMatch(bank, 'omotoke', 'nun dada'), true, bank);
    assert.ok(nameMatchScore('omotoke nun dada', bank) >= NAME_MATCH_AUTO, bank);
  }
  // The other way round: one word on file, two at the bank.
  assert.equal(identityNamesMatch('Omotoke Nun Dada', 'Omotoke', 'Nundada'), true);
  assert.equal(identityNamesMatch('Chukwu Emeka Obi', 'Chukwuemeka', 'Obi'), true);
});

test('a different person still fails', () => {
  for (const bank of ['Omotoke Dada', 'Omotoke Nun', 'Nundada', 'O N Dada', 'O Nundada', 'Omotola Nun Dada', 'Omotoke Nun Dare', 'Tunde Nun Dada', 'N Dada', 'Omotoke N D', '']) {
    assert.equal(identityNamesMatch(bank, 'omotoke', 'nun dada'), false, bank);
  }
  assert.equal(identityNamesMatch('J Smith', 'John', 'Smith'), false);
  assert.equal(identityNamesMatch('John Smith', 'John', ''), false);
  assert.ok(nameMatchScore('John Smith', 'J Smith') < NAME_MATCH_AUTO);
  assert.ok(nameMatchScore('John Smith', 'Jane Smith') < NAME_MATCH_AUTO);
  assert.ok(nameMatchScore('Omotoke Nun Dada', 'Nundada') < NAME_MATCH_AUTO);
});

test('plain matches behave as before', () => {
  assert.equal(identityNamesMatch('ADA NGOZI OBI', 'Ada', 'Obi'), true);
  assert.equal(identityNamesMatch('OBI ADA', 'Ada', 'Obi'), true);
  assert.equal(nameMatchScore('Ada Obi', 'Ada Ngozi Obi'), 1);
  assert.equal(nameMatchScore('Ada Obi', 'Obi'), 0.5);
});

test('accepted bank names compare without case, accents or punctuation', () => {
  assert.equal(sameNameText('OMOTOKE  NUN-DADA', 'omotoke nun dada'), true);
  assert.equal(sameNameText('Omotoke Nundada', 'Omotoke Nun Dada'), false);
  assert.equal(sameNameText('', ''), false);
});
