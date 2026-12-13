import test from 'node:test';
import assert from 'node:assert/strict';
import { MIN_DEAL_AMOUNT, checkAgreementUpdate, checkMilestoneUpdate, checkStatic } from './write-guard-rules';
import { RULES } from './rules';

const funded = {
    status: 'READY_FOR_RELEASE', senderId: 'buyer', recipientId: 'seller', amount: 1000, currency: 'NGN',
    recipientAccountNumber: '0123456789', recipientBankCode: '058', participants: ['buyer', 'seller'],
};

test('only the sender can release', () => {
    assert.equal(checkAgreementUpdate({ status: 'PROCESSING_RELEASE' }, funded, 'seller'), 'ONLY_SENDER_CAN_RELEASE');
    assert.equal(checkAgreementUpdate({ status: 'PROCESSING_RELEASE' }, funded, 'buyer'), null);
    assert.equal(checkAgreementUpdate({ status: 'PROCESSING_RELEASE' }, { ...funded, senderId: null }, 'seller'), 'ONLY_SENDER_CAN_RELEASE');
});

test('payout account and parties are locked after draft', () => {
    for (const field of ['recipientAccountNumber', 'recipientBankCode', 'senderId', 'recipientId', 'amount']) {
        assert.equal(checkAgreementUpdate({ [field]: 'x' }, funded, 'seller'), `LOCKED_FIELD_${field}`);
    }
    assert.equal(checkAgreementUpdate({ participants: ['seller', 'friend'] }, funded, 'seller'), 'LOCKED_FIELD_participants');
    assert.equal(checkAgreementUpdate({ recipientAccountNumber: 'x' }, { ...funded, status: 'AWAITING_RECIPIENT' }, 'joiner'), 'LOCKED_FIELD_recipientAccountNumber');
    assert.equal(checkAgreementUpdate({ amount: 5 }, { ...funded, status: 'DRAFT' }, 'seller'), null);
});

test('the whole row the app sends passes, including null relations', () => {
    assert.equal(checkAgreementUpdate({ ...funded, senderId: null, description: 'new' }, funded, 'seller'), null);
    assert.equal(checkAgreementUpdate({ senderId: 'friend' }, { ...funded, senderId: null }, 'seller'), 'LOCKED_FIELD_senderId');
});

test('every status path the app uses is allowed', () => {
    const paths: [string, string][] = [
        ['DRAFT', 'AWAITING_FUNDING'], ['DRAFT', 'AWAITING_RECIPIENT'], ['AWAITING_FUNDING', 'FUNDED'],
        ['AWAITING_RECIPIENT', 'FUNDED'], ['AWAITING_RECIPIENT', 'REJECTED'], ['AWAITING_FUNDING', 'CANCELLED'],
        ['AWAITING_RECIPIENT', 'CANCELLED'], ['FUNDED', 'IN_PROGRESS'], ['IN_PROGRESS', 'READY_FOR_RELEASE'],
        ['READY_FOR_RELEASE', 'PROCESSING_RELEASE'],
    ];
    for (const [from, to] of paths) assert.equal(checkAgreementUpdate({ status: to }, { ...funded, status: from }, 'buyer'), null, `${from}->${to}`);
});

test('forged status paths are refused', () => {
    const paths: [string, string][] = [
        ['IN_PROGRESS', 'CANCELLED'], ['FUNDED', 'CANCELLED'], ['READY_FOR_RELEASE', 'REJECTED'],
        ['IN_PROGRESS', 'PROCESSING_RELEASE'], ['DRAFT', 'FUNDED'], ['DISPUTED', 'READY_FOR_RELEASE'],
        ['RELEASED', 'CANCELLED'], ['PROCESSING_RELEASE', 'RELEASED'], ['CANCELLED', 'FUNDED'],
        ['FUNDED', 'DISPUTED'], ['IN_PROGRESS', 'DISPUTED'], ['READY_FOR_RELEASE', 'DISPUTED'], ['PROCESSING_RELEASE', 'DISPUTED'],
    ];
    for (const [from, to] of paths) assert.match(checkAgreementUpdate({ status: to }, { ...funded, status: from }, 'buyer') ?? '', /ILLEGAL_TRANSITION/, `${from}->${to}`);
});

test('milestone release follows the parent agreement sender', () => {
    const milestone = { status: 'READY_FOR_RELEASE', amount: 100, agreementId: 'a1' };
    const parent = { ...funded, status: 'IN_PROGRESS' };
    assert.equal(checkMilestoneUpdate({ status: 'PROCESSING_RELEASE' }, milestone, parent, 'seller'), 'ONLY_SENDER_CAN_RELEASE');
    assert.equal(checkMilestoneUpdate({ status: 'PROCESSING_RELEASE' }, milestone, parent, 'buyer'), null);
    assert.equal(checkMilestoneUpdate({ amount: 900 }, milestone, parent, 'seller'), 'LOCKED_FIELD_amount');
    assert.equal(checkMilestoneUpdate({ agreementId: 'a2' }, milestone, parent, 'seller'), 'LOCKED_FIELD_agreementId');
    assert.equal(checkMilestoneUpdate({ status: 'RELEASED' }, milestone, parent, 'buyer'), 'ILLEGAL_TRANSITION_READY_FOR_RELEASE_TO_RELEASED');
    assert.equal(checkMilestoneUpdate({}, milestone, null, 'buyer'), 'NOT_FOUND');
});

test('a stage starts only after payment and only the seller marks the live stage done', () => {
    const parent = { ...funded, status: 'IN_PROGRESS', activeMilestoneId: 'm1' };
    const pending = { id: 'm1', status: 'PENDING', amount: 100, agreementId: 'a1' };
    assert.equal(checkMilestoneUpdate({ status: 'IN_PROGRESS' }, pending, { ...funded, status: 'DRAFT' }, 'seller'), 'DEAL_NOT_STARTED');
    assert.equal(checkMilestoneUpdate({ status: 'IN_PROGRESS' }, pending, { ...funded, status: 'AWAITING_FUNDING' }, 'buyer'), 'DEAL_NOT_STARTED');
    assert.equal(checkMilestoneUpdate({ status: 'IN_PROGRESS' }, pending, { ...funded, status: 'FUNDED' }, 'buyer'), null);
    assert.equal(checkMilestoneUpdate({ status: 'IN_PROGRESS' }, pending, parent, 'seller'), null);
    const working = { ...pending, status: 'IN_PROGRESS' };
    assert.equal(checkMilestoneUpdate({ status: 'READY_FOR_RELEASE' }, working, parent, 'seller'), null);
    assert.equal(checkMilestoneUpdate({ status: 'READY_FOR_RELEASE' }, working, parent, 'buyer'), 'ONLY_SELLER_CAN_MARK_DONE');
    assert.equal(checkMilestoneUpdate({ status: 'READY_FOR_RELEASE' }, working, { ...parent, status: 'FUNDED' }, 'seller'), 'DEAL_NOT_STARTED');
    assert.equal(checkMilestoneUpdate({ status: 'READY_FOR_RELEASE' }, { ...working, id: 'm2' }, parent, 'seller'), 'NOT_THE_ACTIVE_STAGE');
    // Saving the same status again, or other fields, is not a move.
    assert.equal(checkMilestoneUpdate({ status: 'IN_PROGRESS', name: 'x' }, working, { ...funded, status: 'DRAFT' }, 'seller'), null);
});

test('static rules', () => {
    assert.equal(checkStatic('listPayoutDestinations', { filter: { userId: { eq: 'me' } } }, 'me'), null);
    assert.equal(checkStatic('listPayoutDestinations', {}, 'me'), 'FILTER_BY_OWN_USER_REQUIRED');
    assert.equal(checkStatic('listPayoutDestinations', { filter: { userId: { eq: 'you' } } }, 'me'), 'FILTER_BY_OWN_USER_REQUIRED');
    assert.equal(checkStatic('createAgreement', { input: { status: 'DRAFT', initiatorId: 'me', amount: 1_500 } }, 'me'), null);
    // The smallest deal: refused below it, when missing, and when it is not a number.
    assert.equal(MIN_DEAL_AMOUNT, RULES.minDealAmount);
    for (const amount of [1_499.99, 1, 0, -5, undefined, '5000', NaN]) assert.equal(checkStatic('createAgreement', { input: { status: 'DRAFT', initiatorId: 'me', amount } }, 'me'), 'AMOUNT_BELOW_MINIMUM');
    assert.equal(checkStatic('createAgreement', { input: { status: 'FUNDED', initiatorId: 'me' } }, 'me'), 'MUST_START_AS_DRAFT');
    assert.equal(checkStatic('createAgreement', { input: { status: 'DRAFT', initiatorId: 'you' } }, 'me'), 'INITIATOR_MUST_BE_CALLER');
    assert.equal(checkStatic('createMilestone', { input: { status: 'RELEASED' } }, 'me'), 'MUST_START_AS_PENDING');
    for (const f of ['createPayout', 'updatePayout', 'deletePayout', 'createRefund', 'deleteAgreement', 'updateDispute']) {
        assert.match(checkStatic(f, { input: {} }, 'me') ?? '', /CLIENT_WRITE_DENIED/);
    }
});

test('only clear refusals count as definite payout failures', async () => {
    const { isDefiniteFailure } = await import('./payout-outcome');
    assert.equal(isDefiniteFailure(400, null), true);
    assert.equal(isDefiniteFailure(200, { status: 'failed' }), true);
    for (const status of [500, 502, 503, 504, 408, 409]) assert.equal(isDefiniteFailure(status, null), false, String(status));
    assert.equal(isDefiniteFailure(200, null), false);
});

test('delivery progress cannot be rewound or cleared', () => {
    const shipped = { ...funded, status: 'IN_PROGRESS', physicalDeliveryContext: { status: 'IN_TRANSIT' } };
    assert.equal(checkAgreementUpdate({ physicalDeliveryContext: { status: 'AWAITING_PACKAGING' } }, shipped, 'buyer'), 'DELIVERY_CANNOT_GO_BACK');
    assert.equal(checkAgreementUpdate({ physicalDeliveryContext: null }, shipped, 'buyer'), 'DELIVERY_CANNOT_GO_BACK');
    assert.equal(checkAgreementUpdate({ physicalDeliveryContext: { status: 'IN_TRANSIT' } }, shipped, 'buyer'), null);
    assert.equal(checkAgreementUpdate({ description: 'x' }, shipped, 'buyer'), null);
    const packing = { ...funded, status: 'IN_PROGRESS', physicalDeliveryContext: { status: 'AWAITING_PACKAGING' } };
    assert.equal(checkAgreementUpdate({ physicalDeliveryContext: { status: 'AWAITING_DISPATCH' } }, packing, 'seller'), null);
});

test('settings that affect release timing and fees lock after draft', () => {
    for (const field of ['inspectionWindowSec', 'isPerishable', 'deliveryMethod', 'feeBearer', 'expectedReleaseDate']) {
        assert.equal(checkAgreementUpdate({ [field]: 1 }, funded, 'seller'), `LOCKED_FIELD_${field}`);
    }
});

test('server status changes follow the state machine', async () => {
    const { canTransition, moveAgreement } = await import('./agreement-state');
    assert.equal(canTransition('DISPUTED', 'IN_PROGRESS'), true);
    assert.equal(canTransition('RELEASED', 'CANCELLED'), false);
    assert.equal(canTransition('CANCELLED', 'FUNDED'), false);
    assert.equal(canTransition('READY_FOR_RELEASE', 'READY_FOR_RELEASE'), true);
    let calls = 0;
    const client = { graphql: async () => { calls++; return { data: { updateAgreement: { id: 'a' } } }; } };
    assert.equal(await moveAgreement(client, { id: 'a', status: 'RELEASED' }, 'CANCELLED', {}, 'x'), false);
    assert.equal(calls, 0);
    assert.equal(await moveAgreement(client, { id: 'a', status: 'IN_PROGRESS' }, 'DISPUTED', {}, 'x'), true);
    assert.equal(calls, 1);
});

test('delivery codes are keyed and older hashes still work', async () => {
    const { hashHandoverCode, handoverCodeMatches, sha256 } = await import('./proof-chain');
    const stored = hashHandoverCode('123456', 'key');
    assert.notEqual(stored, hashHandoverCode('123456', 'other-key'));
    assert.equal(handoverCodeMatches('123456', stored, 'key'), true);
    assert.equal(handoverCodeMatches('000000', stored, 'key'), false);
    assert.equal(handoverCodeMatches('123456', sha256('123456'), 'key'), true);
    assert.equal(handoverCodeMatches('123456', null, 'key'), false);
});

test('names need every word to match', async () => {
    const { nameMatchScore, NAME_MATCH_AUTO } = await import('./name-match');
    assert.ok(nameMatchScore('Tunde Bakare', 'BAKARE TUNDE ADE') >= NAME_MATCH_AUTO);
    assert.ok(nameMatchScore('Tunde Bakare', 'Bakare') < NAME_MATCH_AUTO);
    assert.ok(nameMatchScore('Tunde Bakare', 'Emeka Bakare') < NAME_MATCH_AUTO);
});

test('forged authors and locked user fields are refused', async () => {
    const { checkUserUpdate } = await import('./write-guard-rules');
    assert.equal(checkStatic('createDispute', { input: { raisedById: 'you' } }, 'me'), 'SERVER_FIELDS_ONLY');
    assert.equal(checkStatic('createDispute', { input: { raisedById: 'me', status: 'OPEN' } }, 'me'), 'SERVER_FIELDS_ONLY', 'the app can never write a case: only disputeAction opens one');
    assert.equal(checkStatic('createDispute', { input: { raisedById: 'me', status: 'OPEN', stage: 'DECIDED', decision: 'RELEASE_TO_SELLER' } }, 'me'), 'SERVER_FIELDS_ONLY');
    assert.equal(checkStatic('createAgreementMessage', { input: { senderId: 'you' } }, 'me'), 'SENDER_MUST_BE_CALLER');
    assert.equal(checkStatic('createRating', { input: { raterId: 'you' } }, 'me'), 'RATER_MUST_BE_CALLER');
    assert.equal(checkStatic('createUser', { input: { id: 'you' } }, 'me'), 'USER_ID_MUST_BE_CALLER');
    assert.equal(checkStatic('createPayoutDestination', { input: { userId: 'you' } }, 'me'), 'OWNER_MUST_BE_CALLER');
    assert.equal(checkStatic('createPayoutDestination', { input: {} }, 'me'), null);
    assert.match(checkStatic('deleteUser', { input: {} }, 'me') ?? '', /DENIED/);
    assert.equal(checkUserUpdate({ identityId: 'x' }, { identityId: 'y' }), 'LOCKED_FIELD_identityId');
    assert.equal(checkUserUpdate({ identityId: 'x' }, { identityId: null }), null);
    assert.equal(checkUserUpdate({ firstName: 'Z' }, { firstName: 'A', nameLocked: true }), 'LOCKED_FIELD_firstName');
    assert.equal(checkUserUpdate({ firstName: 'Z' }, { firstName: 'A' }), null);
    assert.equal(checkUserUpdate({ firstName: 'A' }, { firstName: 'A', nameLocked: true }), null);
});

test('delivery code locks after five wrong tries', async () => {
    const { setHandoverCode, checkHandoverCode } = await import('./handover-code');
    const { FakeDb } = await import('../../test-support/fake-backend');
    const client = new FakeDb().client();
    await setHandoverCode(client, 's', '123456', 'k');
    for (let i = 0; i < 5; i++) assert.equal(await checkHandoverCode(client, { id: 's' }, '000000', 'k'), 'WRONG');
    assert.equal(await checkHandoverCode(client, { id: 's' }, '123456', 'k'), 'LOCKED');
    await assert.rejects(setHandoverCode(client, 's', '654321', 'k'), /CODE_LOCKED/);
    assert.equal(await checkHandoverCode(client, { id: 's' }, '123456', 'k', Date.now() + 30 * 60_000), 'OK');
});

test('the app cannot verify its own email or move a verified flag to another address', async () => {
  const { checkUserUpdate } = await import('./write-guard-rules');
  assert.equal(checkUserUpdate({ isEmailVerified: true }, { isEmailVerified: false }), 'SERVER_VERIFIES_EMAIL');
  assert.equal(checkUserUpdate({ email: 'victim@example.com' }, { email: 'me@example.com', isEmailVerified: true }), 'SERVER_VERIFIES_EMAIL');
  assert.equal(checkUserUpdate({ email: 'new@example.com', isEmailVerified: false }, { email: 'me@example.com', isEmailVerified: true }), null);
  assert.equal(checkUserUpdate({ email: 'me@example.com', isEmailVerified: true, firstName: 'A' }, { email: 'me@example.com', isEmailVerified: true }), null, 'unchanged values in a full-object update pass');
});

test('profile contact details follow Cognito after signup', async () => {
  const { contactRefresh } = await import('./contact-verification');
  const stored = { phoneNumber: '+2348000000001', isPhoneVerified: false, email: 'a@example.com', isEmailVerified: true };
  assert.deepEqual(contactRefresh(stored, { phone_number: '+2348000000001', phone_number_verified: 'true', email: 'a@example.com', email_verified: 'true' }), { isPhoneVerified: true });
  assert.deepEqual(contactRefresh(stored, { phone_number: '+2348000000001', phone_number_verified: 'false', email: 'a@example.com', email_verified: 'true' }), {});
  assert.deepEqual(contactRefresh(stored, { phone_number: '+2348000000001', email: 'b@example.com', email_verified: 'false' }), { email: 'b@example.com', isEmailVerified: false });
});

test('the app cannot open a dispute by setting the status; only disputeAction can', () => {
    for (const from of ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE']) {
        assert.match(checkAgreementUpdate({ status: 'DISPUTED' }, { ...funded, status: from }, 'seller') ?? '', /ILLEGAL_TRANSITION/, from);
    }
});

test('goods move to ready-for-release only through the delivery flow', () => {
    const goods = { ...funded, status: 'IN_PROGRESS', category: 'physical_goods' };
    assert.equal(checkAgreementUpdate({ status: 'READY_FOR_RELEASE' }, goods, 'seller'), 'USE_DELIVERY_FLOW');
    assert.equal(checkAgreementUpdate({ status: 'READY_FOR_RELEASE' }, { ...funded, status: 'IN_PROGRESS', category: 'services', activeShipmentId: 's1' }, 'seller'), 'USE_DELIVERY_FLOW');
    assert.equal(checkAgreementUpdate({ status: 'READY_FOR_RELEASE' }, { ...funded, status: 'IN_PROGRESS', category: 'services' }, 'seller'), null);
});

test('the app cannot write where a sale came from or when the seller last asked for a payout retry', () => {
  const stored = { id: 'a', status: 'FUNDED', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'] };
  assert.equal(checkAgreementUpdate({ paymentLinkChannel: 'VIDEO' }, stored, 'seller'), 'SERVER_FIELDS_ONLY');
  assert.equal(checkAgreementUpdate({ sellerPayoutRetryAt: '2026-12-08T00:00:00Z' }, stored, 'seller'), 'SERVER_FIELDS_ONLY');
});
