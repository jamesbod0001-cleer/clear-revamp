import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, normalize } from 'node:path';
import { fileURLToPath } from 'node:url';
import { FakeDb } from '../test-support/fake-backend';
import { idRequiredFromDayOne } from '../functions/shared/business-env';
import { ID_REQUIRED_TEXT, LimitExceededError, assertWithinLimit, describeLimit, lagosDay, limitFor } from '../functions/shared/limits';
import { updateVolume } from '../functions/shared/volume-reservations';
import { limitsAnswer, knowledgeFallback } from '../functions/shared/support-knowledge';
import { RULES } from '../functions/shared/rules';

/** Runs `body` as a deploy where ID is (or is not) required from day one, then puts the setting back. */
async function withRule(required: boolean, body: () => unknown | Promise<unknown>) {
  const before = process.env.ID_REQUIRED_FROM_DAY_ONE;
  process.env.ID_REQUIRED_FROM_DAY_ONE = required ? 'true' : 'false';
  try { await body(); } finally {
    if (before === undefined) delete process.env.ID_REQUIRED_FROM_DAY_ONE; else process.env.ID_REQUIRED_FROM_DAY_ONE = before;
  }
}

test('production always requires ID from day one; testing and sandboxes only when asked', () => {
  const prod = { AMPLIFY_DATA_BUSINESS_ENV: 'prod', AWS_BRANCH: 'main' } as any;
  assert.equal(idRequiredFromDayOne(prod), 'true');
  // No setting can give production a phone-only allowance.
  assert.equal(idRequiredFromDayOne({ ...prod, ID_REQUIRED_FROM_DAY_ONE: 'false' }), 'true');
  assert.equal(idRequiredFromDayOne({ AMPLIFY_DATA_BUSINESS_ENV: 'prod', AWS_BRANCH: 'release' } as any), 'true');
  // The testing branch runs live rails but keeps the allowance so it can be exercised without a real NIN.
  const testing = { AMPLIFY_DATA_BUSINESS_ENV: 'prod', AWS_BRANCH: 'testing' } as any;
  assert.equal(idRequiredFromDayOne(testing), 'false');
  assert.equal(idRequiredFromDayOne({ ...testing, ID_REQUIRED_FROM_DAY_ONE: 'true' }), 'true');
  // A branch that only looks like testing is production.
  assert.equal(idRequiredFromDayOne({ AMPLIFY_DATA_BUSINESS_ENV: 'prod', AWS_BRANCH: 'testing-admin' } as any), 'true');
  assert.equal(idRequiredFromDayOne({ AMPLIFY_DATA_BUSINESS_ENV: 'sandbox', AWS_BRANCH: 'dev' } as any), 'false');
  assert.equal(idRequiredFromDayOne({ AMPLIFY_DATA_BUSINESS_ENV: 'sandbox', AWS_BRANCH: 'dev', ID_REQUIRED_FROM_DAY_ONE: 'true' } as any), 'true');
  assert.equal(idRequiredFromDayOne({} as any), 'false'); // local sandbox
});

test('a phone-only account has no allowance where ID is required, and the testing allowance otherwise', async () => {
  await withRule(true, () => {
    assert.equal(limitFor('PHONE'), 0);
    assert.equal(limitFor('NIN'), RULES.limits.NIN);
    assert.deepEqual(describeLimit({ kycTier: 'PHONE' }),
      { tier: 'PHONE', limit: 0, used: 0, remaining: 0, nextTier: 'NIN', nextLimit: RULES.limits.NIN });
    assert.equal(describeLimit({ kycTier: 'NIN', dayVolume: 1000, dayVolumeDate: lagosDay() }).remaining, RULES.limits.NIN - 1000);
  });
  await withRule(false, () => {
    assert.equal(limitFor('PHONE'), RULES.limits.PHONE);
    assert.equal(describeLimit({ kycTier: 'PHONE' }).remaining, RULES.limits.PHONE);
  });
});

test('where ID is required, an unverified account cannot start, join or be paid for any amount', async () => {
  const db = new FakeDb();
  db.seed('User', { id: 'new', kycTier: 'PHONE', lifetimeVolume: 0 });
  db.seed('User', { id: 'verified', kycTier: 'NIN', lifetimeVolume: 0 });
  await withRule(true, async () => {
    for (const amount of [100, 2500, 49_999]) {
      await assert.rejects(assertWithinLimit(db.client(), 'new', amount), (e: any) => {
        assert.ok(e instanceof LimitExceededError);
        assert.equal(e.idRequired, true);
        assert.equal(e.message, `LIMIT_EXCEEDED|${ID_REQUIRED_TEXT}`);
        return true;
      });
    }
    // Verifying is the whole remedy: the same person, verified, can transact straight away.
    assert.equal((await assertWithinLimit(db.client(), 'verified', 2500)).remaining, RULES.limits.NIN);
    // Money cannot be held for a deal while either side is unverified, whoever is paying.
    const store = db.client().volumeStore;
    await assert.rejects(updateVolume({ id: 'd1', senderId: 'verified', recipientId: 'new', amount: 2500 }, 'reserve', store), /LIMIT_EXCEEDED/);
    await assert.rejects(updateVolume({ id: 'd2', senderId: 'new', recipientId: 'verified', amount: 2500 }, 'reserve', store), /LIMIT_EXCEEDED/);
    assert.equal(db.table('User').get('verified')!.reservedVolume ?? 0, 0);
  });
  // The same account on a testing deploy keeps its allowance.
  await withRule(false, async () => {
    assert.equal((await assertWithinLimit(db.client(), 'new', 2500)).remaining, RULES.limits.PHONE);
  });
});

test('money already held for an unverified account still completes after the rule turns on', async () => {
  const db = new FakeDb();
  db.seed('User', { id: 'buyer', kycTier: 'PHONE', lifetimeVolume: 0 });
  db.seed('User', { id: 'seller', kycTier: 'PHONE', lifetimeVolume: 0 });
  const store = db.client().volumeStore;
  const deal = { id: 'old', senderId: 'buyer', recipientId: 'seller', amount: 2500 };
  await withRule(false, () => updateVolume(deal, 'reserve', store));
  await withRule(true, async () => {
    await updateVolume(deal, 'count', store);
    assert.equal(db.table('User').get('seller')!.lifetimeVolume, 2500);
    assert.equal(db.table('User').get('seller')!.reservedVolume, 0);
  });
});

test('the support assistant answers with the rule this deploy enforces', async () => {
  await withRule(true, () => {
    assert.match(limitsAnswer(), /^Every account verifies with NIN or BVN and a selfie before its first transaction\./);
    assert.match(limitsAnswer(), /NIN or BVN verified you can pay or be paid ₦50,000 a day\. Add the other number and it is ₦200,000 a day/);
    assert.doesNotMatch(limitsAnswer(), /Unverified accounts/);
    assert.equal(knowledgeFallback('what is my limit'), limitsAnswer());
  });
  await withRule(false, () => {
    assert.match(limitsAnswer(), /^Unverified accounts can pay or be paid ₦50,000 a day\. With your NIN or BVN verified/);
  });
});

// Every function that can reach the limits must be told the rule, or it would quietly fall back to the testing allowance.
test('every function that reads the limits declares the day-one setting', () => {
  const functions = fileURLToPath(new URL('../functions', import.meta.url));
  const imports = /(?:import|export)\s[^;]*?from\s+['"](\.[^'"]+)['"]|import\(\s*['"](\.[^'"]+)['"]\s*\)/g;
  const seen = new Map<string, Set<string>>();
  const resolve = (from: string, spec: string) => {
    const base = normalize(join(dirname(from), spec));
    return [`${base}.ts`, join(base, 'index.ts'), base].find((p) => existsSync(p) && statSync(p).isFile());
  };
  const reach = (file: string): Set<string> => {
    const known = seen.get(file);
    if (known) return known;
    const out = new Set<string>();
    seen.set(file, out);
    for (const m of readFileSync(file, 'utf8').matchAll(imports)) {
      const next = resolve(file, m[1] ?? m[2]);
      if (!next || next.endsWith('.test.ts')) continue;
      out.add(next);
      for (const deeper of reach(next)) out.add(deeper);
    }
    return out;
  };
  const limits = join(functions, 'shared', 'limits.ts');
  const readers = readdirSync(functions).filter((name) => {
    const handler = join(functions, name, 'handler.ts');
    return existsSync(handler) && reach(handler).has(limits);
  });
  assert.ok(readers.includes('client-write') && readers.includes('join-agreement') && readers.includes('get-account-limit'));
  const missing = readers.filter((name) =>
    !/ID_REQUIRED_FROM_DAY_ONE:\s*idRequiredFromDayOne\(\)/.test(readFileSync(join(functions, name, 'resource.ts'), 'utf8')));
  assert.deepEqual(missing, []);
});
