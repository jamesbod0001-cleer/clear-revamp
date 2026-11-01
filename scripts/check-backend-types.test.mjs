import test from 'node:test';
import assert from 'node:assert/strict';
import { typecheckExitCode } from './check-backend-types.mjs';

const generated = "amplify/functions/a.ts(1,1): error TS2307: Cannot find module '$amplify/env/a' or its corresponding type declarations.";
test('type errors and compiler failures fail CI; only absent generated env modules are ignored', () => {
  assert.equal(typecheckExitCode({ status: 0 }), 0);
  assert.equal(typecheckExitCode({ status: 2, stdout: generated }), 0);
  assert.equal(typecheckExitCode({ status: 2, stdout: `${generated}\na.ts(1,1): error TS2322: Type mismatch.` }), 1);
  assert.equal(typecheckExitCode({ status: 2, stdout: "error TS2307: Cannot find module 'missing-package' or its corresponding type declarations." }), 1);
  assert.equal(typecheckExitCode({ status: 1, stderr: 'compiler crashed' }), 1);
  assert.equal(typecheckExitCode({ status: null, error: new Error('ENOENT') }), 1);
});
