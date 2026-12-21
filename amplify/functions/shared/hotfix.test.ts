import { test } from 'node:test';
import assert from 'node:assert/strict';
import { authorizeProxyRequest } from '../flutterwave-proxy/proxy-policy';
import { evaluateCharge, verifyAgreementFunding, canPayOut, refundableAmount, partiesAreDistinct, canAcceptFunding } from './funding-check';
import { resolveBusinessEnv } from './business-env';
import { listAll } from './list-all';

const META = JSON.stringify({ amount: 1, meta: { cleer_agreement_id: 'a1' } });
const denied = (m: string, e: string, p?: string | null, h?: string | null) =>
    assert.throws(() => authorizeProxyRequest(m, e, p, h), { name: 'PROXY_FORBIDDEN' }, `${m} ${e}`);

test('proxy allows every call the app makes', () => {
    for (const [m, e, p] of [
        ['GET', '/banks?country=NG'], ['POST', '/banks/account-resolve', '{}'], ['POST', '/customers', '{}'],
        ['POST', '/payment-methods', '{}'], ['GET', '/payment-methods/pmd_1-a'], ['POST', '/virtual-accounts', META],
        ['POST', '/charges', META], ['GET', '/charges/chg_1'], ['PUT', '/charges/chg_1', '{"authorization":{"type":"otp"}}'],
        ['GET', '/charges?virtual_account_id=van_1&page=1&size=10'], ['GET', '/charges?reference=abc&page=1&size=10'],
    ] as const) assert.equal(authorizeProxyRequest(m, e, p).endpoint, e);
    assert.deepEqual(authorizeProxyRequest('POST', '/customers', '{}', '{"X-Idempotency-Key":"k"}').headers, { 'X-Idempotency-Key': 'k' });
});

test('proxy refuses money-out, host escapes and path tricks', () => {
    for (const e of ['/direct-transfers', '/refunds', '/transfers', '/charges/', '/customers/', '@attacker.com/', '.attacker.com/', '/charges/../refunds', '//attacker.com', '/charges/a/b', '/banks?country=NG&x=1', '/charges/a?x=1']) denied('POST', e, META);
    denied('DELETE', '/charges/chg_1');
    denied('POST', '/charges/chg_1', META);
});

test('proxy refuses unfiltered or unknown charge listing', () => {
    denied('GET', '/charges');
    denied('GET', '/charges?page=1&size=100');
    denied('GET', '/charges?status=succeeded');
    denied('GET', '/charges?virtual_account_id=');
    denied('GET', '/charges?reference=a&evil=1');
});

test('proxy refuses header overrides and unsafe bodies', () => {
    for (const h of ['{"Authorization":"Bearer x"}', '{"authorization":"x"}', '{"Host":"attacker.com"}', 'not json', '[]', '{"X-Idempotency-Key":1}']) denied('POST', '/customers', '{}', h);
    denied('PUT', '/charges/chg_1', '{"meta":{"cleer_agreement_id":"other"},"authorization":{}}');
    denied('PUT', '/charges/chg_1', '{}');
    denied('POST', '/charges', '{"amount":1}');
    denied('POST', '/virtual-accounts', 'nope');
});

const agreement = { id: 'abcd1234-ffff', amount: 1000, currency: 'NGN', senderId: 's', recipientId: 'r' };
const ref = 'abcd123412345678';
const good = { id: 'chg_1', status: 'succeeded', amount: 1000, currency: 'NGN', reference: ref, meta: { cleer_agreement_id: agreement.id } };

test('charge check catches underpayment, wrong currency, unpaid and unbound charges', () => {
    assert.equal(evaluateCharge(good, agreement, ref).ok, true);
    const reason = (c: any, r = ref) => { const x = evaluateCharge(c, agreement, r); return x.ok ? 'ok' : x.reason; };
    assert.equal(reason({ ...good, amount: 1 }), 'UNDERPAID');
    assert.equal(reason({ ...good, amount: undefined }), 'UNDERPAID');
    assert.equal(reason({ ...good, currency: 'USD' }), 'CURRENCY_MISMATCH');
    assert.equal(reason({ ...good, status: 'pending' }), 'CHARGE_NOT_SUCCESSFUL');
    assert.equal(reason(null), 'CHARGE_NOT_FOUND');
    assert.equal(reason({ ...good, meta: { cleer_agreement_id: 'other' } }), 'CHARGE_NOT_BOUND_TO_AGREEMENT');
    assert.equal(reason(good, 'otherref'), 'CHARGE_NOT_BOUND_TO_AGREEMENT');
    assert.equal(reason({ ...good, meta: null, reference: 'zzzz123412345678' }, 'zzzz123412345678'), 'CHARGE_NOT_BOUND_TO_AGREEMENT');
    assert.equal(reason({ ...good, meta: null }), 'ok');
});

const deps = (over: any = {}) => ({
    listSuccessfulTransactions: async () => [{ agreementId: agreement.id, reference: ref, flutterwaveId: 'chg_1' }],
    listTransactionsByChargeId: async () => [{ agreementId: agreement.id }],
    fetchCharge: async () => good,
    listVirtualAccountCharges: async () => [good],
    ...over,
});

test('funding verification fails closed', async () => {
    assert.equal((await verifyAgreementFunding(agreement, deps())).ok, true);
    assert.deepEqual(await verifyAgreementFunding(agreement, deps({ listSuccessfulTransactions: async () => [] })), { ok: false, reason: 'NO_SUCCESSFUL_TRANSACTION' });
    assert.deepEqual(await verifyAgreementFunding(agreement, deps({ listTransactionsByChargeId: async () => [{ agreementId: 'other' }] })), { ok: false, reason: 'CHARGE_REUSED' });
    assert.deepEqual(await verifyAgreementFunding(agreement, deps({ fetchCharge: async () => ({ ...good, amount: 1 }) })), { ok: false, reason: 'UNDERPAID' });
    await assert.rejects(verifyAgreementFunding(agreement, deps({ fetchCharge: async () => { throw new Error('boom'); } })));
});

test('funding verification resolves bank-transfer virtual accounts', async () => {
    const r = await verifyAgreementFunding(agreement, deps({
        listSuccessfulTransactions: async () => [{ agreementId: agreement.id, reference: ref, flutterwaveId: 'van_1' }],
        listVirtualAccountCharges: async () => [{ ...good, status: 'pending' }, good],
    }));
    assert.equal(r.ok, true);
});

test('payout cap covers overpaying milestones and agreement edits', () => {
    assert.equal(canPayOut(1000, [], 1000, 1000), true);
    assert.equal(canPayOut(1000, [], 5000, 1000) , true);
    assert.equal(canPayOut(5000, [], 5000, 1000), false);
    assert.equal(canPayOut(600, [{ status: 'SUCCESSFUL', amount: 500 }], 1000, 1000), false);
    assert.equal(canPayOut(500, [{ status: 'FAILED', amount: 500 }, { status: 'PENDING', amount: 500 }], 1000, 1000), true);
    assert.equal(canPayOut(0, [], 1000, 1000), false);
});

test('refunds stop once the seller has been paid', () => {
    assert.equal(refundableAmount('RELEASED', 1000, 1000, [], false), 0);
    assert.equal(refundableAmount('PROCESSING_RELEASE', 1000, 1000, [], false), 0);
    assert.equal(refundableAmount('IN_PROGRESS', 1000, 1000, [{ status: 'PENDING', amount: 1000 }], false), 0);
    assert.equal(refundableAmount('IN_PROGRESS', 1000, 1000, [], false), 1000);
    assert.equal(refundableAmount('IN_PROGRESS', 9999, 1000, [], false), 1000);
    assert.equal(refundableAmount('IN_PROGRESS', 1000, 1000, [{ status: 'SUCCESSFUL', amount: 400 }], true), 600);
});

test('self-dealing and late funding are refused', () => {
    assert.equal(partiesAreDistinct(agreement), true);
    assert.equal(partiesAreDistinct({ ...agreement, recipientId: 's' }), false);
    assert.equal(partiesAreDistinct({ ...agreement, recipientId: null }), false);
    assert.equal(partiesAreDistinct({ ...agreement, senderId: null, initiatorId: 'i', initiatorRole: 'SENDER' }), true);
    for (const s of ['CANCELLED', 'REJECTED', 'RELEASED', 'DISPUTED', null]) assert.equal(canAcceptFunding(s), false);
    for (const s of ['DRAFT', 'AWAITING_FUNDING', 'AWAITING_RECIPIENT']) assert.equal(canAcceptFunding(s), true);
});

test('hosted deploys must declare the environment', () => {
    assert.equal(resolveBusinessEnv({}), 'sandbox');
    assert.equal(resolveBusinessEnv({ AWS_BRANCH: 'main', AMPLIFY_DATA_BUSINESS_ENV: 'prod' }), 'prod');
    assert.throws(() => resolveBusinessEnv({ AWS_BRANCH: 'main' }));
    assert.throws(() => resolveBusinessEnv({ AMPLIFY_DATA_BUSINESS_ENV: 'production' }));
});

test('listAll follows every page and surfaces errors', async () => {
    const pages: any = { start: { data: [], nextToken: 'b' }, b: { data: [1], nextToken: 'c' }, c: { data: [2] } };
    assert.deepEqual(await listAll<number>(async (t) => pages[t ?? 'start']), [1, 2]);
    await assert.rejects(listAll(async () => ({ errors: ['x'] })));
});

test('refund ceiling follows the charge and what the seller was paid', async () => {
    const { refundCeiling } = await import('./funding-check');
    assert.equal(refundCeiling('IN_PROGRESS', 1020, [], false), 1020);
    assert.equal(refundCeiling('RELEASED', 1020, [], false), 0);
    assert.equal(refundCeiling('IN_PROGRESS', 1020, [{ status: 'SUCCESSFUL', amount: 100 }], false), 0);
    assert.equal(refundCeiling('IN_PROGRESS', 1020, [{ status: 'SUCCESSFUL', amount: 100 }], true), 920);
    assert.equal(refundCeiling('IN_PROGRESS', 1020, [{ status: 'FAILED', amount: 100 }], false), 1020);
});

test('conditional update reports a lost race instead of throwing', async () => {
    const { updateAgreementIfStatus } = await import('./conditional-update');
    assert.equal(await updateAgreementIfStatus({ graphql: async () => ({ data: { updateAgreement: { id: 'a' } } }) }, { id: 'a' }, 'FUNDED'), true);
    assert.equal(await updateAgreementIfStatus({ graphql: async () => ({ errors: [{}] }) }, { id: 'a' }, 'FUNDED'), false);
    assert.equal(await updateAgreementIfStatus({ graphql: async () => { throw { errors: [{}] }; } }, { id: 'a' }, 'FUNDED'), false);
    assert.equal(await updateAgreementIfStatus({ graphql: async () => ({ data: {} }) }, { id: 'a' }, 'FUNDED'), false);
    let sent: any;
    await updateAgreementIfStatus({ graphql: async (q: any) => { sent = q; return {}; } }, { id: 'a' }, 'FUNDED');
    assert.deepEqual(sent.variables.condition, { status: { eq: 'FUNDED' } });
});

test('ledger flags money out without enough money in', async () => {
    const { ledgerMismatch, stuckItems } = await import('./ledger');
    assert.equal(ledgerMismatch(1000, [{ status: 'SUCCESSFUL', amount: 600 }], [{ status: 'PENDING', amount: 400 }]), null);
    assert.ok(ledgerMismatch(1000, [{ status: 'SUCCESSFUL', amount: 600 }], [{ status: 'PENDING', amount: 401 }]));
    assert.ok(ledgerMismatch(null, [{ status: 'PENDING', amount: 1 }], []));
    assert.equal(ledgerMismatch(null, [{ status: 'FAILED', amount: 1 }], []), null);
    const now = Date.parse('2026-10-31T12:00:00Z');
    const rows = [{ status: 'PENDING', amount: 1, createdAt: '2026-10-31T01:00:00Z' }, { status: 'PENDING', amount: 1, createdAt: '2026-10-31T11:00:00Z' }, { status: 'SUCCESSFUL', amount: 1, createdAt: '2026-10-30T00:00:00Z' }];
    assert.equal(stuckItems(rows, now, 6 * 3_600_000).length, 1);
});

test('an approval only covers the exact request, once', async () => {
    const { samePayload, useApproval } = await import('./approvals');
    assert.equal(samePayload('{"agreementId":"a","reason":"X"}', { reason: 'X', agreementId: 'a', approvalId: 'z' }), true);
    assert.equal(samePayload('{"agreementId":"a"}', { agreementId: 'b', approvalId: 'z' }), false);
    assert.equal(samePayload({ amount: 1 }, { amount: 2 }), false);
    assert.equal(await useApproval({ graphql: async () => ({}) }, 'a'), true);
    assert.equal(await useApproval({ graphql: async () => { throw new Error('condition failed'); } }, 'a'), false);
});

test('the write gateway only passes approved fields and claims', async () => {
    const r = await import('./client-write-rules');
    const tx = r.transactionCreateInput({ agreementId: 'a', reference: 'x', flutterwaveId: 'f', amount: 1, status: 'SUCCESSFUL', owner: 'someone' }, 'me');
    assert.equal(tx.status, 'PENDING');
    assert.equal(tx.owner, 'me');
    const m = r.milestoneCreateInput({ agreementId: 'a', amount: 5, status: 'RELEASED', participants: ['evil'] }, ['b', 's']);
    assert.equal(m.status, 'PENDING');
    assert.deepEqual(m.participants, ['b', 's']);
    assert.equal(r.needsVerifiedFunding('AWAITING_FUNDING', 'FUNDED'), true);
    assert.equal(r.needsVerifiedFunding('FUNDED', 'IN_PROGRESS'), false);
    assert.equal(r.needsVerifiedFunding('DRAFT', 'AWAITING_FUNDING'), false);
    assert.equal(r.deliveryRoleRefusal({ physicalDeliveryContext: { status: 'AWAITING_DISPATCH' } }, {}, false), 'ONLY_SELLER_CAN_DISPATCH');
    assert.equal(r.deliveryRoleRefusal({ physicalDeliveryContext: { status: 'AWAITING_DISPATCH' } }, {}, true), null);
    const patch = r.agreementPatch({ status: 'PROCESSING_RELEASE', releaseEligibleAt: '2000-01-01T00:00:00Z', amount: 1 }, { status: 'READY_FOR_RELEASE' }, 0);
    assert.equal(patch.releaseEligibleAt, new Date(2 * 3_600_000).toISOString());
    assert.equal(patch.amount, undefined);
    assert.equal(r.transactionUpdateRefusal('FAILED', { owner: 'x', status: 'PENDING' }, 'me'), 'NOT_FOUND');
    assert.equal(r.transactionUpdateRefusal('FAILED', { owner: 'me', status: 'SUCCESSFUL' }, 'me'), 'ALREADY_SETTLED');
    assert.equal(r.transactionUpdateRefusal('SUCCESSFUL', { owner: 'me', status: 'PENDING' }, 'me'), null);
});

test('wallet stays closed and its ledger always balances', async () => {
    const { postingError, balanceKobo, post, walletIsOpen } = await import('./wallet-ledger');
    assert.equal(walletIsOpen({}), false);
    assert.equal(walletIsOpen({ WALLET_ENABLED: 'true' }), false);
    assert.equal(walletIsOpen({ WALLET_ENABLED: 'false', WALLET_PARTNER: 'x' }), false);
    assert.equal(walletIsOpen({ WALLET_ENABLED: 'true', WALLET_PARTNER: 'x' }), true);
    const good = [{ accountId: 'A', direction: 'DEBIT' as const, amountKobo: 100 }, { accountId: 'B', direction: 'CREDIT' as const, amountKobo: 100 }];
    assert.equal(postingError(good), null);
    assert.equal(postingError([good[0], { ...good[1], amountKobo: 99 }]), 'UNBALANCED');
    assert.equal(postingError([good[0], { ...good[1], amountKobo: 1.5 }]), 'INVALID_AMOUNT');
    assert.equal(balanceKobo([{ direction: 'CREDIT', amountKobo: 500 }, { direction: 'DEBIT', amountKobo: 200 }]), 300);
    const seen = new Set<string>();
    const client = { models: { WalletLedgerLine: { create: async (r: any) => { if (seen.has(r.id)) return { errors: [{}] }; seen.add(r.id); return {}; } } } };
    await post(client, 'p1', good, 'memo');
    await assert.rejects(post(client, 'p1', good, 'memo'), /POSTING_ALREADY_EXISTS/);
});

test('product rules match across backend, web and app', async () => {
    const { readFileSync } = await import('node:fs');
    const { RULES, gatewayFeeFor } = await import('./rules');
    // @ts-expect-error plain JS module without types
    const web: any = await import('../../../web_reference/src/rules.js');
    assert.equal(web.gatewayFee(12345), gatewayFeeFor(12345), 'fee rounding');
    assert.equal(web.RULES.fees.gatewayRate, RULES.fees.gatewayRate);
    assert.deepEqual(Object.keys(web.FEE_POLICY).sort(), Object.keys((await import('./rules')).FEE_POLICY).sort());
    const dart = readFileSync('packages/cleer_core/lib/config/cleer_rules.dart', 'utf8');
    const num = (name: string) => Number(new RegExp(`${name} = ([\\d.]+)`).exec(dart)?.[1]);
    const hours = (name: string) => Number(new RegExp(`${name} = Duration\\(hours: (\\d+)\\)`).exec(dart)?.[1]) * 3_600_000;
    assert.equal(num('gatewayFeeRate'), RULES.fees.gatewayRate);
    assert.equal(num('limitPhone'), RULES.limits.PHONE);
    assert.equal(num('limitId'), RULES.limits.NIN);
    assert.equal(num('limitBusiness'), RULES.limits.BUSINESS);
    assert.equal(hours('inspectionStandard'), RULES.inspection.standardMs);
    assert.equal(hours('inspectionPerishable'), RULES.inspection.perishableMs);
    assert.equal(hours('inspectionGold'), RULES.inspection.goldMs);
    assert.equal(hours('sellerAcceptWindow'), RULES.cancellation.acceptMs);
    assert.equal(hours('payAfterAcceptWindow'), RULES.cancellation.payAfterAcceptMs);
    assert.equal(hours('cancelRequestReply'), RULES.cancellation.requestReplyMs);
    assert.equal(hours('passwordResetReleaseWait'), RULES.security.passwordResetReleaseWaitMs);
    assert.equal(num('referralReward'), RULES.referral.reward);
    // At the door (door-outcome.ts): the 24-hour "late" rule and both refusal reason lists.
    const doorRules = await import('./door-outcome');
    assert.equal(hours('refusalLateAfter'), doorRules.LATE_REFUSAL_AFTER_MS);
    const list = (name: string) => JSON.parse((new RegExp(`${name} = (\\[[^\\]]*\\])`).exec(dart)?.[1] ?? '[]').replace(/'/g, '"'));
    assert.deepEqual(list('refusalSellerFault'), [...doorRules.SELLER_FAULT_REFUSALS]);
    assert.deepEqual(list('refusalBuyerChoice'), [...doorRules.BUYER_CHOICE_REFUSALS]);
    assert.equal(/walletEnabled = (\w+)/.exec(dart)?.[1], String(RULES.walletEnabled));
    assert.equal(RULES.walletEnabled, false);
});

test('level perks, fee sharing and deadlines', async () => {
    const { feeShares, cashbackFor, milestoneSilenceOver, decisionOverdue } = await import('./level-perks');
    assert.deepEqual(feeShares(1000, 'SENDER'), { buyer: 250, seller: 0 });
    assert.deepEqual(feeShares(1000, null), { buyer: 250, seller: 0 });
    assert.deepEqual(feeShares(1000, 'RECIPIENT'), { buyer: 0, seller: 250 });
    assert.deepEqual(feeShares(1000, 'SPLIT'), { buyer: 125, seller: 125 });
    // 2.5% + ₦150, never below ₦250 or above ₦5,000.
    assert.deepEqual(feeShares(10_000, 'SENDER'), { buyer: 400, seller: 0 });
    assert.deepEqual(feeShares(1_000_000, 'SENDER'), { buyer: 5000, seller: 0 });
    // Only a deal already paid under a retired fee-free promo still carries feeWaived; its figures stay as collected.
    assert.deepEqual(feeShares(1000, 'SENDER', true), { buyer: 0, seller: 0 });
    assert.deepEqual(feeShares(1000, 'RECIPIENT', true), { buyer: 0, seller: 0 });
    assert.deepEqual(feeShares(1000, 'SENDER', false), { buyer: 250, seller: 0 });
    assert.equal(cashbackFor('SILVER', 20), 2);
    assert.equal(cashbackFor('GOLD', 20), 5);
    assert.equal(cashbackFor('PLATINUM', 20), 5);
    assert.equal(cashbackFor('BRONZE', 20), 0);
    assert.equal(cashbackFor('GOLD', 20, true), 0);
    assert.equal(cashbackFor('GOLD', 0), 0);
    const now = Date.parse('2026-11-05T00:00:00Z');
    assert.equal(milestoneSilenceOver({ status: 'READY_FOR_RELEASE', updatedAt: '2026-11-01T00:00:00Z' }, now), true);
    assert.equal(milestoneSilenceOver({ status: 'READY_FOR_RELEASE', updatedAt: '2026-11-04T00:00:00Z' }, now), false);
    assert.equal(milestoneSilenceOver({ status: 'DISPUTED', updatedAt: '2026-11-01T00:00:00Z' }, now), false);
    assert.equal(decisionOverdue({ status: 'UNDER_REVIEW', createdAt: '2026-11-01T00:00:00Z' }, now), true);
    assert.equal(decisionOverdue({ status: 'RESOLVED', createdAt: '2026-11-01T00:00:00Z' }, now), false);
});

test('v3 charges map onto the same funding checks', async () => {
    const { toProviderCharge, isV3Id } = await import('./flutterwave-v3');
    const { evaluateCharge } = await import('./funding-check');
    assert.equal(isV3Id('hosted_x'), true);
    assert.equal(isV3Id('v3_1'), true);
    assert.equal(isV3Id('chg_1'), false);
    const charge = toProviderCharge({ id: 9, status: 'successful', amount: 1020, currency: 'NGN', tx_ref: 'abcd1234-x', meta: { cleer_agreement_id: 'abcd1234-ffff' } });
    assert.equal(charge?.id, 'v3_9');
    assert.equal(evaluateCharge(charge, { id: 'abcd1234-ffff', amount: 1000, currency: 'NGN' }, 'abcd1234-x').ok, true);
    assert.equal(evaluateCharge(charge, { id: 'other', amount: 1000, currency: 'NGN' }, 'abcd1234-x').ok, false);
});

test('the lock flag closes card entry through the proxy', () => {
    const card = JSON.stringify({ type: 'card' });
    assert.doesNotThrow(() => authorizeProxyRequest('POST', '/payment-methods', card));
    process.env.LOCK_CLIENT_ACCESS = 'true';
    try {
        assert.throws(() => authorizeProxyRequest('POST', '/payment-methods', card), { name: 'PROXY_FORBIDDEN' });
        assert.throws(() => authorizeProxyRequest('PUT', '/charges/c1', JSON.stringify({ authorization: {} })), { name: 'PROXY_FORBIDDEN' });
        assert.doesNotThrow(() => authorizeProxyRequest('POST', '/payment-methods', JSON.stringify({ type: 'ussd' })));
    } finally { delete process.env.LOCK_CLIENT_ACCESS; }
});

test('proof file rules read the key safely', async () => {
    const { ownerFolderOf, agreementInPath, isProofKey } = await import('./proof-access');
    assert.equal(ownerFolderOf('deliveries/abc/x/1.jpg'), 'abc');
    assert.equal(ownerFolderOf('kyc/abc/1.jpg'), null);
    assert.equal(agreementInPath('agreements/a1/photo.jpg'), 'a1');
    assert.equal(isProofKey('kyc/abc/1.jpg'), false);
    assert.equal(isProofKey('agreements/../kyc/1.jpg'), false);
    assert.equal(isProofKey('disputes/abc/1.jpg'), true);
});

test('charge list filters cannot be duplicated or combined to bypass ownership checks', () => {
    denied('GET', '/charges?reference=mine&reference=someone-else');
    denied('GET', '/charges?reference=mine&virtual_account_id=van_someone');
});

test('fee waivers are retired: no win-back offer, and a buyer is never paid back a fee outside a refund', async () => {
    const rules: any = await import('./rules');
    assert.equal(rules.winbackOffer, undefined);
    assert.equal(rules.waivedFeeRefund, undefined);
    assert.equal(rules.RULES.winback, undefined);
});

test('meetup check-ins count within 50 m; no location never blocks', async () => {
    const { checkAtDoor, MEETUP_RADIUS_M } = await import('./door-check');
    const place = { lat: 6.6018, lng: 3.3515 };
    const now = Date.now(), at = new Date(now).toISOString();
    assert.equal(checkAtDoor(place, { lat: 6.6020, lng: 3.3515, accuracyM: 5, at }, now, MEETUP_RADIUS_M), 'AT_DOOR');   // ~22 m
    assert.equal(checkAtDoor(place, { lat: 6.6030, lng: 3.3515, accuracyM: 5, at }, now, MEETUP_RADIUS_M), 'TOO_FAR');   // ~133 m
    assert.equal(checkAtDoor(place, { at }, now, MEETUP_RADIUS_M), 'UNKNOWN');
    assert.equal(checkAtDoor({ lat: null, lng: null }, { lat: 6.6, lng: 3.3, at }, now, MEETUP_RADIUS_M), 'UNKNOWN');
});
