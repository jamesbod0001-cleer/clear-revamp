import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

// Opening a deal link runs preview-agreement, which makes about ten reads through the data API. On the 3-second
// default it timed out on a cold start and the link showed "Task timed out" instead of the deal (30 Dec 2026).
test('preview-agreement has room for a cold start', () => {
  const src = readFileSync(new URL('../functions/preview-agreement/resource.ts', import.meta.url), 'utf8');
  const m = /timeoutSeconds:\s*(\d+)/.exec(src);
  assert.ok(m, 'preview-agreement must set timeoutSeconds');
  assert.ok(Number(m[1]) >= 10, `timeoutSeconds is ${m[1]}`);
});
