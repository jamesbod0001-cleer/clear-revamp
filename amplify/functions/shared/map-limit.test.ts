import test from 'node:test';
import assert from 'node:assert/strict';
import { mapLimit } from './map-limit';

test('reads run together but never more than the limit at once, and results keep their order', async () => {
  let inFlight = 0, most = 0;
  const out = await mapLimit([30, 5, 20, 1, 10, 2, 15], 3, async (ms, i) => {
    inFlight++; most = Math.max(most, inFlight);
    await new Promise(r => setTimeout(r, ms));
    inFlight--;
    return `${i}:${ms}`;
  });
  assert.deepEqual(out, ['0:30', '1:5', '2:20', '3:1', '4:10', '5:2', '6:15']);
  assert.equal(most, 3);
});

test('the first error rejects, as a loop would; an empty list does nothing', async () => {
  await assert.rejects(mapLimit([1, 2, 3], 2, async n => { if (n === 2) throw new Error('LOOKUP_FAILED'); return n; }), /LOOKUP_FAILED/);
  assert.deepEqual(await mapLimit([], 5, async () => 1), []);
});
