import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

// Functions that hand the rest of a long run on to a fresh run of themselves need permission to invoke
// themselves. Amplify names functions like `amplify-<app>-<branch>-<hash>-monthlystatementslambda<id>`, so a
// name pattern such as `*monthly-statements*` never matches and the hand-on fails. The grant must name the
// function itself, on its own resource policy (a grant on its own role would make the function depend on itself).
const backend = readFileSync(new URL('../backend.ts', import.meta.url), 'utf8');

test('no Lambda invoke grant uses a function-name pattern', () => {
  assert.ok(!/:function:\*/.test(backend), 'backend.ts grants lambda:InvokeFunction on a function-name pattern');
});

for (const [name, fn] of [['reconcile-ledger', 'reconcileLedger'], ['monthly-statements', 'monthlyStatements']]) {
  test(`${name} may invoke itself through its own resource policy`, () => {
    const variable = new RegExp(`const (\\w+) = backend\\.${fn}\\.resources\\.lambda;`).exec(backend)?.[1];
    assert.ok(variable, `no variable holds backend.${fn}.resources.lambda`);
    const grant = `${variable}.addPermission('SelfContinue', { principal: ${variable}.role!, action: 'lambda:InvokeFunction' })`;
    assert.ok(backend.includes(grant), `missing: ${grant}`);
  });
}
