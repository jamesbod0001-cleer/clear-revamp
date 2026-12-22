import { test } from 'node:test';
import assert from 'node:assert/strict';
import { emailSignup, type EmailSignupDeps, type EmailSignupPayload, type EmailSignupSession } from './email-signup';
const handle = 'a'.repeat(64), input = { handle, email: 'Test@example.com', phone: '+14695550123' };
function fixture() {
  let now = Date.parse('2026-11-13T08:00:00Z'), sends = 0, handoffs = 0;
  const rows = new Map<string, EmailSignupSession>(), provisioned: EmailSignupPayload[] = [];
  let verify: (code: string) => Promise<void> = async code => { if (code !== '123456') throw Object.assign(new Error('Wrong code'), { name: 'CodeMismatchException' }); };
  const d: EmailSignupDeps = {
    now: () => now,
    get: async id => rows.has(id) ? structuredClone(rows.get(id)) : undefined,
    create: async row => { if (rows.has(row.id)) throw new Error('ConditionalCheckFailedException'); rows.set(row.id, structuredClone(row)); },
    save: async (before, patch) => { const current = rows.get(before.id)!; if (current.revision !== before.revision) throw new Error('ConditionalCheckFailedException'); const after = { ...before, ...patch, revision: before.revision + 1 }; rows.set(after.id, structuredClone(after)); return after; },
    reserve: async () => {}, seal: async p => JSON.stringify(p), open: async s => JSON.parse(s),
    provision: async p => { provisioned.push(p); return 'private-native-access-token'; },
    sendCode: async () => { sends++; }, verifyEmail: async (_token, email, code) => { assert.equal(email, 'test@example.com'); await verify(code); },
    handoff: async () => { handoffs++; },
  };
  return { d, rows, provisioned, setVerify: (fn: typeof verify) => { verify = fn; }, advance: (ms: number) => { now += ms; }, get sends() { return sends; }, get handoffs() { return handoffs; } };
}
test('email signup never returns authentication secrets before email ownership is proved', async () => {
  const f = fixture();
  const start = await emailSignup(f.d, 'start', { ...input, username: 'admin', password: 'attacker-chosen' }, 'ip');
  assert.deepEqual(start, { complete: false, destination: 't***@example.com', deliveryMedium: 'EMAIL' });
  assert.match(f.provisioned[0].username, /^email-/);
  assert.notEqual(f.provisioned[0].privatePassword, 'attacker-chosen');
  assert.notEqual(f.provisioned[0].privatePassword, f.provisioned[0].bootstrapPassword);
  assert.equal(f.handoffs, 0);
  await assert.rejects(emailSignup(f.d, 'confirm', { handle, code: '000000' }, 'ip'), /Wrong code/);
  assert.equal(f.handoffs, 0);
  const done = await emailSignup(f.d, 'confirm', { handle, code: '123456' }, 'ip');
  assert.equal(done.complete, true); assert.equal(f.handoffs, 1);
  const again = await emailSignup(f.d, 'confirm', { handle, code: '123456' }, 'ip');
  assert.deepEqual(again, done); assert.equal(f.handoffs, 1, 'retry must never reset the password after completion');
});
test('retries retain the pending identity; changed contacts cannot reuse a code session', async () => {
  const f = fixture(); await emailSignup(f.d, 'start', input, 'ip');
  await emailSignup(f.d, 'start', input, 'ip');
  assert.equal(f.sends, 1); assert.equal(f.provisioned.length, 1);
  await assert.rejects(emailSignup(f.d, 'start', { ...input, email: 'other@example.com' }, 'ip'), /SIGNUP_CONTACT_CHANGED/);
  await assert.rejects(emailSignup(f.d, 'resend', { handle }, 'ip'), /SIGNUP_RESEND_COOLDOWN/);
  f.advance(46_000); await emailSignup(f.d, 'resend', { handle }, 'ip'); assert.equal(f.sends, 2);
});
test('expired sessions and exhausted attempts cannot obtain a login handoff', async () => {
  const f = fixture(); await emailSignup(f.d, 'start', input, 'ip');
  for (let i = 0; i < 5; i++) await assert.rejects(emailSignup(f.d, 'confirm', { handle, code: '000000' }, 'ip'));
  await assert.rejects(emailSignup(f.d, 'confirm', { handle, code: '123456' }, 'ip'), /SIGNUP_ATTEMPTS_EXCEEDED/);
  assert.equal(f.handoffs, 0); f.advance(601_000);
  await assert.rejects(emailSignup(f.d, 'confirm', { handle, code: '123456' }, 'ip'), /SIGNUP_SESSION_EXPIRED/);
});
test('simultaneous confirmation cannot race two password handoffs', async () => {
  const f = fixture(); await emailSignup(f.d, 'start', input, 'ip');
  let release!: () => void, entered!: () => void;
  const waiting = new Promise<void>(r => { entered = r; });
  f.setVerify(async () => { entered(); await new Promise<void>(r => { release = r; }); });
  const first = emailSignup(f.d, 'confirm', { handle, code: '123456' }, 'ip'); await waiting;
  await assert.rejects(emailSignup(f.d, 'confirm', { handle, code: '123456' }, 'ip'), /SIGNUP_REQUEST_IN_PROGRESS/);
  release(); await first; assert.equal(f.handoffs, 1);
});
test('delivery failures preserve the same server-owned identity for a safe retry', async () => {
  const f = fixture(); const send = f.d.sendCode;
  f.d.sendCode = async () => { throw new Error('delivery-failed'); };
  await assert.rejects(emailSignup(f.d, 'start', input, 'ip'), /delivery-failed/);
  const username = f.provisioned[0].username;
  f.advance(46_000); f.d.sendCode = send;
  await emailSignup(f.d, 'start', input, 'ip');
  assert.equal(f.provisioned[1].username, username);
});
test('an interrupted confirmation resumes without reprovisioning an already-proved email identity', async () => {
  const f = fixture(); await emailSignup(f.d, 'start', input, 'ip');
  const row = [...f.rows.values()][0];
  f.rows.set(row.id, { ...row, state: 'VERIFYING', leaseUntil: f.d.now() + 45_000 });
  f.advance(46_000);
  const resumed = await emailSignup(f.d, 'start', input, 'ip');
  assert.equal(resumed.complete, false); assert.equal(f.provisioned.length, 1); assert.equal(f.sends, 1);
  assert.equal([...f.rows.values()][0].state, 'PENDING');
});

test('caller IP is the address AWS saw, not its edge server or a forged entry, and the daily cap is configurable', async () => {
  const { callerIp, emailDailyCap } = await import('./email-signup');
  // "<caller>, <AWS edge>": the edge changes per request, so it is never the key.
  assert.equal(callerIp('203.0.113.9, 70.132.7.21'), '203.0.113.9');
  assert.equal(callerIp('203.0.113.9, 64.252.88.4'), '203.0.113.9', 'the same caller through another edge server');
  assert.equal(callerIp('6.6.6.6, 203.0.113.9, 70.132.7.21'), '203.0.113.9', 'a forged leading entry is ignored');
  assert.equal(callerIp('203.0.113.9'), '203.0.113.9');
  assert.equal(callerIp(undefined), 'unknown');
  assert.equal(emailDailyCap({}), 40);
  assert.equal(emailDailyCap({ EMAIL_SIGNUP_DAILY_CAP: '500' }), 500);
  assert.equal(emailDailyCap({ EMAIL_SIGNUP_DAILY_CAP: 'lots' }), 40);
});
test('each send reserves the caller address as well as the shared allowance, in one all-or-nothing request', async () => {
  const f = fixture(), seen: string[][] = [];
  f.d.reserve = async keys => { seen.push(keys.map(k => k.key.split(':')[0])); };
  await emailSignup(f.d, 'start', input, '203.0.113.9');
  const delivery = seen.find(keys => keys.includes('delivery-global-day'))!;
  assert.ok(delivery.includes('delivery-ip-hour') && delivery.includes('delivery-ip-day'));
});
