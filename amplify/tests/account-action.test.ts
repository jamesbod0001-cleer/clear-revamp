import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';

// Close account → "I had a bad dispute experience" → "Request a review" files something staff actually see.

const db = new FakeDb();
const ADA_PASSWORD = 'Market-day-2026';
(globalThis as any).__fakeClient = db.client();
process.env.USER_POOL_ID = 'pool';
// The sign-in service: Ada signs in as "ada-login". Every call is kept so a test can see what was asked of it.
const cognitoCalls: { kind: string; input: any }[] = [];
let cognitoAnswer: (kind: string, input: any) => any = () => ({});
(CognitoIdentityProviderClient.prototype as any).send = async (command: any) => {
  const kind = command.constructor.name, input = command.input;
  cognitoCalls.push({ kind, input });
  if (kind === 'ListUsersCommand') return { Users: input.Filter === 'sub = "ada"' ? [{ Username: 'ada-login' }] : [] };
  if (kind === 'InitiateAuthCommand') {
    if (input.AuthParameters.PASSWORD === ADA_PASSWORD) return { AuthenticationResult: { AccessToken: 'token' } };
    const e = new Error('Incorrect username or password.'); e.name = 'NotAuthorizedException'; throw e;
  }
  return cognitoAnswer(kind, input);
};
const { handler } = await import('../functions/account-action/handler');
const act = async (action: string, payload: any = {}, sub = 'ada') =>
  JSON.parse(await handler({ identity: { sub }, arguments: { action, payload } } as any, {} as any, () => undefined) as string);

beforeEach(() => {
  cognitoCalls.length = 0;
  cognitoAnswer = () => ({});
  db.tables.clear();
  db.seed('User', { id: 'ada', firstName: 'Ada', lastName: 'Okafor', accountStatus: 'ACTIVE' });
});

test('a dispute review request opens a case and puts the customer’s chat in the team queue', async () => {
  const out = await act('requestDisputeReview', { reason: 'DISPUTE' });
  assert.equal(out.ok, true);
  const [thread] = db.rows('SupportThread');
  assert.equal(thread.status, 'WAITING_HUMAN');
  assert.equal(thread.userId, 'ada');
  assert.equal(out.threadId, thread.id);
  const [c] = db.rows('ExceptionCase');
  assert.equal(c.status, 'OPEN');
  assert.equal(c.userId, 'ada');
  assert.match(c.summary, /Senior review of a dispute/);
  const texts = db.rows('SupportMessage').map(m => m.text);
  assert.ok(texts.some(t => /senior case manager will reply in this chat within 24 hours/.test(t)));
  assert.equal(db.rows('ExitSurvey')[0].outcome, 'CONTACTED_SUPPORT');
  assert.equal(db.rows('ExitSurvey')[0].reason, 'DISPUTE');
});

test('an open chat is reused and asking twice doesn’t open a second case', async () => {
  db.seed('SupportThread', { id: 't1', userId: 'ada', status: 'AI', channel: 'IN_APP', participants: ['ada'], createdAt: '2026-12-01T00:00:00Z' });
  await act('requestDisputeReview', { reason: 'DISPUTE' });
  const again = await act('requestDisputeReview', { reason: 'DISPUTE' });
  assert.equal(again.alreadyRequested, true);
  assert.equal(db.rows('SupportThread').length, 1);
  assert.equal(db.table('SupportThread').get('t1')!.status, 'WAITING_HUMAN');
  assert.equal(db.rows('ExceptionCase').length, 1);
});

test('the exit offer that waived a fee has ended: nothing is granted and pausing still works', async () => {
  await assert.rejects(act('claimOffer', { reason: 'FEES' }), /OFFER_ENDED/);
  assert.equal(db.rows('Promo').length, 0);
  assert.equal(db.rows('ExitSurvey').filter(x => x.outcome === 'CLAIMED_OFFER').length, 0);
  const paused = await act('pause', { reason: 'FEES' });
  assert.equal(paused.ok, true);
  assert.equal(db.table('User').get('ada')!.accountStatus, 'PAUSED');
});

test('signing out other devices ends every sign-in on the account, even ones with no device of their own', async () => {
  // A browser sign-in has no device to forget; only ending every sign-in reaches it. The app then signs in again.
  const out = await act('signOutEverywhere');
  assert.equal(out.ok, true);
  assert.deepEqual(cognitoCalls.filter(c => c.kind === 'AdminUserGlobalSignOutCommand').map(c => c.input), [{ UserPoolId: 'pool', Username: 'ada-login' }]);
  await assert.rejects(act('signOutEverywhere', {}, 'nobody'), /SIGN_OUT_FAILED/);
});

test('closing the account needs the account’s password; a wrong one changes nothing and says so', async () => {
  const closedOut = () => cognitoCalls.filter(c => ['AdminUserGlobalSignOutCommand', 'AdminDisableUserCommand'].includes(c.kind));
  await assert.rejects(act('close', { reason: 'FEES' }), /REAUTH_REQUIRED/);
  await assert.rejects(act('close', { reason: 'FEES', password: 'not-it-2026' }), /WRONG_PASSWORD\|That password isn’t right/);
  assert.equal(db.table('User').get('ada')!.accountStatus, 'ACTIVE');
  assert.deepEqual(closedOut(), []);
  assert.equal(db.rows('ExitSurvey').length, 0);

  const out = await act('close', { reason: 'FEES', password: ADA_PASSWORD });
  assert.equal(out.ok, true);
  assert.equal(db.table('User').get('ada')!.accountStatus, 'CLOSED');
  assert.deepEqual(closedOut().map(c => c.kind), ['AdminUserGlobalSignOutCommand', 'AdminDisableUserCommand']);
});
