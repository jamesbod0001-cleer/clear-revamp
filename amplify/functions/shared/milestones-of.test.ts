import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { milestonesOf, resetMilestoneFallbackNotice } from './milestones-of';

const pages = <T>(rows: T[][]) => (token?: string | null) => {
  const i = token ? Number(token) : 0;
  return Promise.resolve({ data: rows[i], nextToken: i + 1 < rows.length ? String(i + 1) : null });
};

beforeEach(() => resetMilestoneFallbackNotice());

test('a deal’s stages come from the agreementId index, every page, and the whole table is never scanned', async () => {
  const asked: any[] = [];
  const read = pages([[{ id: 'm1' }, { id: 'm2' }], [{ id: 'm3' }], [{ id: 'm4' }]]);
  const client = { models: { Milestone: {
    milestonesByAgreement: (key: any, opts: any) => { asked.push({ key, opts }); return read(opts.nextToken); },
    list: () => { throw new Error('scanned'); },
  } } };
  const rows = await milestonesOf(client, 'deal-1');
  assert.deepEqual(rows.map((r: any) => r.id), ['m1', 'm2', 'm3', 'm4']);
  assert.deepEqual(asked.map(a => a.key), [{ agreementId: 'deal-1' }, { agreementId: 'deal-1' }, { agreementId: 'deal-1' }]);
  assert.deepEqual(asked.map(a => a.opts.nextToken), [undefined, '1', '2']);
});

test('an extra filter is applied on the index query', async () => {
  let opts: any;
  const client = { models: { Milestone: { milestonesByAgreement: (_k: any, o: any) => { opts = o; return Promise.resolve({ data: [{ id: 'm1', order: 0 }], nextToken: null }); } } } };
  await milestonesOf(client, 'deal-1', { order: { eq: 0 } });
  assert.deepEqual(opts.filter, { order: { eq: 0 } });
});

test('while the index is still being built it reads the old way, every scan page, and says so once', async (t) => {
  const warn = t.mock.method(console, 'warn', () => {});
  const scans: any[] = [];
  const scan = pages([[{ id: 'm1' }], [], [{ id: 'm2' }]]); // a scan page can match nothing and still have more
  const client = { models: { Milestone: {
    milestonesByAgreement: () => Promise.resolve({ data: null, errors: [{ message: 'The table does not have the specified index' }] }),
    list: (o: any) => { scans.push(o); return scan(o.nextToken); },
  } } };
  assert.deepEqual((await milestonesOf(client, 'deal-1', { order: { eq: 0 } })).map((r: any) => r.id), ['m1', 'm2']);
  assert.deepEqual(scans[0].filter, { agreementId: { eq: 'deal-1' }, order: { eq: 0 } });
  assert.equal(scans.length, 3);
  await milestonesOf(client, 'deal-2');
  assert.equal(warn.mock.callCount(), 1, 'logged once, not on every read');
  assert.match(String(warn.mock.calls[0].arguments[0]), /MILESTONE_INDEX_UNAVAILABLE/);
});

test('a client that doesn’t know the index yet reads the old way too', async (t) => {
  t.mock.method(console, 'warn', () => {});
  const client = { models: { Milestone: { list: (o: any) => pages([[{ id: 'm1' }]])(o.nextToken) } } };
  assert.deepEqual((await milestonesOf(client, 'deal-1')).map((r: any) => r.id), ['m1']);
});

test('a scan that fails too is an error, as before (callers retry)', async (t) => {
  t.mock.method(console, 'warn', () => {});
  const client = { models: { Milestone: {
    milestonesByAgreement: () => Promise.reject(new Error('down')),
    list: () => Promise.resolve({ data: null, errors: [{ message: 'down' }] }),
  } } };
  await assert.rejects(milestonesOf(client, 'deal-1'), /List failed/);
});
