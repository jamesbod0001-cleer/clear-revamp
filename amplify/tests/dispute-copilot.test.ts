import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { disputeCopilot } from '../functions/shared/dispute-copilot';
function seed() {
  const db = new FakeDb(); db.seed('Dispute', { id: 'd', agreementId: 'a', status: 'OPEN', reason: 'DAMAGED' });
  db.seed('Agreement', { id: 'a', description: 'Contact +2348035551234', recipientAccountNumber: '0123456789', amount: 1000 });
  return db;
}
test('Copilot gets redacted records and cannot invent valid sources or move money', async () => {
  const db = seed();
  const result = await disputeCopilot(db.client(), 'd', 'Summarize', async (context) => {
    assert.doesNotMatch(context, /2348035551234|0123456789/);
    return JSON.stringify({ summary: 'More proof is needed.', suggestedDecision: 'REFUND_BUYER', sourceIds: ['invented'] });
  });
  assert.equal(result.suggestedDecision, 'HUMAN_REVIEW');
  assert.equal(db.table('Dispute').get('d')!.status, 'OPEN');
  assert.equal(db.rows('Refund').length, 0);
});
test('Copilot labels a rules fallback when the model is unavailable', async () => {
  const result = await disputeCopilot(seed().client(), 'd', 'Summarize', async () => { throw new Error('no model access'); });
  assert.equal(result.mode, 'RULES'); assert.equal(result.suggestedDecision, 'HUMAN_REVIEW');
  assert.equal(result.missingEvidence.length, 1);
});
test('a partial dispute snapshot cannot produce an executable settlement recommendation', async () => {
  const db = seed();
  db.seed('DisputeEvidence', { id:'e', disputeId:'d', side:'BUYER', kind:'PHOTO' });
  const client: any = db.client(), models = client.models;
  client.models = new Proxy(models, { get: (target, key) => key === 'DisputeEvidence' ? {
    ...target[key], evidenceByDispute: async () => ({ data: db.rows('DisputeEvidence'), nextToken: 'more' }),
  } : target[key] });
  const result = await disputeCopilot(client, 'd', 'Summarize', async () => JSON.stringify({ summary:'Review the photo.', suggestedDecision:'REFUND_BUYER', sourceIds:['e'], missingEvidence:[] }));
  assert.equal(result.suggestedDecision, 'HUMAN_REVIEW');
  assert.equal(result.chainOk, false);
  assert.ok(result.missingEvidence.some((s: string) => s.includes('Partial snapshot')));
});
