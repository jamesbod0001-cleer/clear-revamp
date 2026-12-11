import test from 'node:test';
import assert from 'node:assert/strict';
import { isGreeting, isMenuWord } from './greeting';

test('every ordinary way of saying hello is a greeting', () => {
  for (const hello of ['hi', 'Hi', 'HI!', 'hello', 'Hello.', 'hey', 'Hi Cleer', 'hi cleer', 'Hello Cleer', 'Hello Cleer!', 'Hi, Cleer', 'Hey Cleer team',
    'Hii', 'hiii', 'Heyyy', 'helloooo', 'Hi 👋', '👋', 'Hello 👋🏾 Cleer', 'Hi there', 'Hello there!', 'Hi please', 'Good morning', 'good morning cleer',
    'Good afternoon o', 'Good evening sir', 'Good day', 'Morning', 'How far', 'how far cleer', 'How are you', 'Hi hi', 'hello hi', 'Hi\nCleer', '  hi  ',
    'Cleer', 'Hallo', 'Sannu', 'Ndewo', 'menu', 'Start', 'home', 'send funds', 'Hi!!!', 'Hi…', 'hi.'])
    assert.equal(isGreeting(hello), true, hello);
});

test('a real question, a number, a code or an answer is not a greeting', () => {
  for (const other of ['1', '2', 'hi 2', 'where is my order', 'hi where is my order', 'hello I want to pay for my phone', 'my parcel is late', 'agent', 'stop',
    'join', 'ABCD-1234', 'hi my code is ABCD-1234', 'Hilda', 'Heyman', 'Homer', 'good', 'morning delivery please', '450k', 'problem', '', '   ',
    'hello '.repeat(12)])
    assert.equal(isGreeting(other), false, JSON.stringify(other));
});

test('inside a flow only the short exact menu words leave it', () => {
  for (const w of ['hi', 'Hello!', 'menu', 'Good morning']) assert.equal(isMenuWord(w), true, w);
  for (const w of ['Hi Cleer', 'How far', 'Sannu', 'Cleer', '👋']) assert.equal(isMenuWord(w), false, w);
});
