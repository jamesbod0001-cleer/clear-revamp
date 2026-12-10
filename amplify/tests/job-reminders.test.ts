import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Svc-7: "We remind you 3 days before, and tell Ngozi if you're late."
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { jobReminderDue, sweepJobReminders } = await import('../functions/shared/job-reminders');

const terms = { kind: 'STAGED', order: 'asoEbi', stages: [{ trigger: 'START' }, { trigger: 'APPROVE' }, { trigger: 'APPROVE' }], readyDate: '2026-12-19', measurements: { Bust: '36' } };
const lagos = (day: string, hh = '10') => Date.parse(`${day}T${hh}:00:00+01:00`);

beforeEach(() => {
  db.tables.clear();
  db.seed('Agreement', { id: 'j1', shortCode: 'DRES-0001', description: 'Ngozi’s dress', status: 'IN_PROGRESS', senderId: 'ngozi', recipientId: 'tola',
    participants: ['ngozi', 'tola'], disbursementType: 'MILESTONES', orderTerms: JSON.stringify(terms) });
  db.seed('Milestone', { id: 'm1', agreementId: 'j1', order: 1, status: 'RELEASED' });
  db.seed('Milestone', { id: 'm2', agreementId: 'j1', order: 2, status: 'RELEASED' });
  db.seed('Milestone', { id: 'm3', agreementId: 'j1', order: 3, status: 'IN_PROGRESS' });
});
const acts = (userId: string) => db.rows('Activity').filter(r => r.userId === userId).map(r => r.heading);

test('what is due by Lagos day', () => {
  const a = db.table('Agreement').get('j1');
  assert.equal(jobReminderDue(a, '2026-12-15'), null);
  assert.equal(jobReminderDue(a, '2026-12-16'), 'REMIND');
  assert.equal(jobReminderDue(a, '2026-12-19'), 'REMIND');
  assert.equal(jobReminderDue(a, '2026-12-20'), 'LATE');
  assert.equal(jobReminderDue({ ...a, status: 'RELEASED' }, '2026-12-20'), null);
  assert.equal(jobReminderDue({ ...a, orderTerms: JSON.stringify({ kind: 'STAGED' }) }, '2026-12-20'), null, 'no ready date, nothing to say');
});

test('the seller is reminded once, 3 days before', async () => {
  await sweepJobReminders(db.client(), lagos('2026-12-15'));
  assert.deepEqual(acts('tola'), []);
  await sweepJobReminders(db.client(), lagos('2026-12-16'));
  await sweepJobReminders(db.client(), lagos('2026-12-17'));
  assert.deepEqual(acts('tola'), ['Ngozi’s dress is due Sat 19 Dec']);
  assert.deepEqual(acts('ngozi'), []);
});

test('past the ready date with the last stage not asked for, both are told once; not when it was asked for', async () => {
  await sweepJobReminders(db.client(), lagos('2026-12-20'));
  await sweepJobReminders(db.client(), lagos('2026-12-21'));
  assert.deepEqual(acts('ngozi'), ['Ngozi’s dress is late']);
  assert.deepEqual(acts('tola'), ['Ngozi’s dress is past its ready date']);
  db.tables.get('Activity')!.clear();
  db.seed('Milestone', { id: 'm3', agreementId: 'j1', order: 3, status: 'READY_FOR_RELEASE' });
  await sweepJobReminders(db.client(), lagos('2026-12-22'));
  assert.deepEqual(db.rows('Activity'), []);
});
