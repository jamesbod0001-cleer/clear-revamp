import assert from 'node:assert/strict';
import test from 'node:test';
import { runAva } from './support-llm';

const model = (turns: any[][]) => {
  let n = 0;
  return async () => ({ stop_reason: 'end_turn', content: turns[n++] ?? [] });
};
const said = (text: string) => ({ type: 'text', text });
const used = (name: string, input: any = {}) => ({ type: 'tool_use', id: `t${name}`, name, input });
const start = () => [{ role: 'user', content: 'Find me a lantern in Ikeja' }];

test('Ava\'s answer stands when she adds a button in the same turn and then closes with nothing', async () => {
  const out = await runAva(start(), async () => 'ok', 4, 'm', model([
    [said('I will search for that.'), used('search_products', { item: 'lantern', area: 'Ikeja' })],
    [said('I found it at QA shop for 2,500 naira.'), used('suggest_screen', { screen: 'agreements' })],
    [],
  ]));
  assert.deepEqual(out, { text: 'I found it at QA shop for 2,500 naira.', refused: false });
});

test('the closing turn\'s words win when Ava says something there', async () => {
  const out = await runAva(start(), async () => 'ok', 4, 'm', model([
    [said('Let me check.'), used('search_products', { item: 'lantern', area: 'Ikeja' })],
    [said('Nothing near Ikeja lists it.')],
  ]));
  assert.equal(out.text, 'Nothing near Ikeja lists it.');
});

test('no words at all is still no answer', async () => {
  const out = await runAva(start(), async () => 'ok', 4, 'm', model([[used('get_my_account')], []]));
  assert.equal(out.text, '');
});
