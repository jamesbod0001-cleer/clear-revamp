import test from 'node:test';
import assert from 'node:assert/strict';
import { claimInvitation, invitationAssignmentError, invitationClaimCondition } from './invitation-claim';
const item = { id: 'a', initiatorRole: 'SENDER', status: 'AWAITING_RECIPIENT', participants: ['buyer', 'seller'], senderId: 'buyer', recipientId: 'seller', acceptedAt: null, linkLocked: true };
test('preassignment and opening do not mean a single-use invitation was accepted', () => {
 assert.equal(invitationAssignmentError(item, 'different-account'), 'LINK_ASSIGNED_TO_OTHER_ACCOUNT');
 assert.equal(invitationAssignmentError(item, 'seller'), null);
 assert.equal(invitationAssignmentError({ ...item, acceptedAt: '2026-11-14T00:00:00Z' }, 'other'), 'LINK_ALREADY_USED');
});
test('claim uses an actual conditional mutation and preserves invitation bindings', async () => {
 let variables: any;
 await claimInvitation({ graphql: async (p: any) => { variables = p.variables; return { data: { updateAgreement: { id: 'a' } } }; } }, { ...item, recipientId: null, participants: ['buyer'] }, 'seller');
 assert.deepEqual(variables.input.participants, ['buyer', 'seller']);
 assert.equal(variables.input.recipientId, 'seller');
 assert.deepEqual(variables.condition, invitationClaimCondition({ ...item, recipientId: null, participants: ['buyer'] }));
 assert.ok(variables.condition.and.some((c: any) => c.or?.some((r: any) => r.linkRevokedAt)));
});
test('database rejection is retryable, not falsely reported as a used link', async () => {
 const client = { graphql: async () => ({ errors: [{ errorType: 'Unauthorized' }] }), models: { Agreement: { get: async () => ({ data: { ...item, recipientId: null, participants: ['buyer'] } }) } } };
 await assert.rejects(claimInvitation(client, item, 'new-seller'), /JOIN_RETRY_REQUIRED/);
});
test('ambiguous response can safely resume the same claimed account', async () => {
 const client = { graphql: async () => { throw new Error('timeout'); }, models: { Agreement: { get: async () => ({ data: item }) } } };
 await claimInvitation(client, item, 'seller');
 await assert.rejects(claimInvitation(client, item, 'different'), /LINK_ASSIGNED_TO_OTHER_ACCOUNT/);
});
