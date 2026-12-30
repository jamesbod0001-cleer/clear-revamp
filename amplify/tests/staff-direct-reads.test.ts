import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { data } from '../data/resource';

// Staff read customer and staff records only through adminQuery / adminAction, which check the office network, the
// authenticator app and write the audit log. A model rule that lets a staff group (ADMIN, SUPER_ADMIN, ...) read rows
// straight from AppSync skips all three. These tests read the schema Amplify deploys, so such a rule can't come back.
const SERVER_ONLY = 'SERVER_ONLY';
// A declaration's rules can run over several lines; join them so each line is one whole declaration.
const sdl: string = (data as any).props.schema.transform().schema.replace(/,\n\s*\{allow:/g, ', {allow:');
const STAFF_GROUPS = ['ADMIN', 'SUPER_ADMIN', 'SUPERVISOR', 'SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS'];

test('no model or field lets a staff group read rows directly', () => {
  const offending: string[] = [];
  for (const line of sdl.split('\n')) {
    // The two staff endpoints themselves are for the ADMIN group: their Lambdas re-check everything on each call.
    if (/^\s*(adminAction|adminQuery)\(/.test(line)) continue;
    for (const rule of line.matchAll(/\{allow: groups[^}]*\}/g)) {
      const groups = /groups: \[([^\]]*)\]/.exec(rule[0])?.[1] ?? '';
      if (groups !== `"${SERVER_ONLY}"`) offending.push(`${line.trim().slice(0, 80)} … ${rule[0]}`);
    }
  }
  assert.deepEqual(offending, []);
});

test('no rule takes its group from a field a row could set', () => {
  assert.doesNotMatch(sdl, /groupsField|groupField/);
});

test('the placeholder group behind server-only rules is not a real Cognito group', () => {
  const auth = readFileSync(new URL('../auth/resource.ts', import.meta.url), 'utf8');
  assert.doesNotMatch(auth, new RegExp(SERVER_ONLY));
  const groups = /groups: \[([^\]]*)\]/.exec(auth)![1];
  assert.deepEqual(groups.split(',').map(g => g.trim().replace(/'/g, '')), STAFF_GROUPS);
  // Staff join a group only by role (admin-action staff.invite / staff.role.change), and the role list is fixed.
  const action = readFileSync(new URL('../functions/admin-action/handler.ts', import.meta.url), 'utf8');
  assert.doesNotMatch(action, new RegExp(SERVER_ONLY));
});

test('staff do not get the live change feed (it lists who took part in every deal)', () => {
  const block = sdl.split('\n').find(l => l.startsWith('type LiveChange '))!;
  assert.match(block, /@auth/);
  assert.match(block, /allow: owner/);
  assert.doesNotMatch(block, new RegExp(STAFF_GROUPS.map(g => `"${g}"`).join('|')));
});

test('the admin console reads nothing straight from AppSync models: only adminQuery and adminAction', () => {
  const files: string[] = [];
  const walk = (dir: string) => { for (const name of readdirSync(dir)) { const path = join(dir, name); if (statSync(path).isDirectory()) walk(path); else if (path.endsWith('.dart') && !path.endsWith('.g.dart')) files.push(path); } };
  walk(new URL('../../apps/cleer_admin/lib', import.meta.url).pathname);
  assert.ok(files.length > 10);
  const direct = files.filter(f => /ModelQueries|ModelMutations|ModelSubscriptions|LiveChangesService|\bsubscribe\(|subscription\s+\w*\s*\{/.test(readFileSync(f, 'utf8')));
  assert.deepEqual(direct, []);
});
