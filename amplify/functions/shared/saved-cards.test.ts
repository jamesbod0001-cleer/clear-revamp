import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { cardFromVerified, cardExpired, deleteSavedCard, listSavedCards, payWithSavedCard, rememberSaveChoice, saveCardAfterVerifiedCharge,
  savedCardHold, savedCardId, savedCardsOffer, type ChargeDeps } from './saved-cards';
import { hostedLockKey, lockedHostedCheckout } from './hosted-checkout-lock';
import { RULES } from './rules';

// Flutterwave is never called: every provider answer below is a stand-in.
const NOW = Date.UTC(2026, 11, 28, 12);
const TOKEN = 'flw-t1o-secret-token-abc';
const verifiedRaw = (over: any = {}) => ({ id: 77, status: 'successful', tx_ref: 'a'.repeat(32), currency: 'NGN', amount: 10_400,
  customer: { email: 'buyer@example.com' },
  card: { first_6digits: '539983', last_4digits: '8381', issuer: 'MASTERCARD GTBANK', country: 'NIGERIA NG', type: 'MASTERCARD', token: TOKEN, expiry: '09/32' }, ...over });

/** A DynamoDB stand-in that understands the few conditions these modules write. */
function memoryStore() {
  const rows = new Map<string, any>();
  const meets = (i: any, row: any) => {
    const c = i.ConditionExpression;
    if (!c) return true;
    if (c === 'attribute_not_exists(id)') return !row;
    const v = i.ExpressionAttributeValues ?? {};
    if (c === '#ref = :ref') return row?.reference === v[':ref'];
    if (c === '#state = :saved AND #ref = :ref') return row?.state === v[':saved'] && row?.reference === v[':ref'];
    if (c === '#state = :claimed') return row?.state === v[':claimed'];
    throw new Error('unexpected condition ' + c);
  };
  const store = { send: async (cmd: any) => {
    const i = cmd.input, k = i.Key?.id ?? i.Item?.id, name = cmd.constructor.name;
    if (name === 'GetCommand') return { Item: rows.get(k) };
    if (!meets(i, rows.get(k))) { const e = new Error('conditional'); e.name = 'ConditionalCheckFailedException'; throw e; }
    if (name === 'PutCommand') { rows.set(k, i.Item); return {}; }
    if (name === 'DeleteCommand') { rows.delete(k); return {}; }
    if (name === 'UpdateCommand') { rows.set(k, { ...rows.get(k), state: i.ExpressionAttributeValues[':ready'] ?? rows.get(k)?.state }); return {}; }
    throw new Error('unexpected ' + name);
  } };
  return { store, rows };
}

function fakeClient() {
  const txs = new Map<string, any>(), cards = new Map<string, any>();
  const client: any = {
    models: {
      Transaction: {
        get: async ({ id }: any) => ({ data: txs.get(id) ?? null }),
        create: async (t: any) => { txs.set(t.id, { ...t }); return { data: t }; },
        transactionsByAgreement: async ({ agreementId }: any) => ({ data: [...txs.values()].filter(t => t.agreementId === agreementId) }),
      },
      SavedCard: {
        get: async ({ id }: any) => ({ data: cards.get(id) ?? null }),
        create: async (c: any) => { cards.set(c.id, { ...c }); return { data: c }; },
        update: async (c: any) => { cards.set(c.id, { ...cards.get(c.id), ...c }); return { data: cards.get(c.id) }; },
        delete: async ({ id }: any) => { cards.delete(id); return { data: { id } }; },
        savedCardsByOwner: async ({ ownerId }: any) => ({ data: [...cards.values()].filter(c => c.ownerId === ownerId) }),
      },
    },
    // settleMoneyFailure's conditional write.
    graphql: async ({ variables }: any) => {
      const t = txs.get(variables.input.id);
      if (!t || t.status !== variables.condition.status.eq) return { data: { updateTransaction: null } };
      txs.set(t.id, { ...t, ...variables.input });
      return { data: { updateTransaction: { id: t.id } } };
    },
  };
  return { client, txs, cards };
}

const noHold = { locked: async () => false, resetAt: async () => 0, devices: async () => [] };

/** A buyer whose card was saved after a verified payment, ready to pay deal-2 with it. */
async function savedSetup() {
  const vault = memoryStore(), locks = memoryStore(), f = fakeClient();
  const ref = 'a'.repeat(32);
  f.txs.set('HOSTED-COL-' + ref, { id: 'HOSTED-COL-' + ref, agreementId: 'deal-1', reference: ref, owner: 'buyer', status: 'SUCCESSFUL', flutterwaveId: 'v3_77', paymentMethodType: 'CARD' });
  await rememberSaveChoice('buyer', 'deal-1', ref, true, { store: vault.store, table: 'vault', now: NOW });
  const outcome = await saveCardAfterVerifiedCharge(f.client, 'HOSTED-COL-' + ref, 'v3_77', { store: vault.store, table: 'vault', now: NOW, fetchTransaction: async () => verifiedRaw() });
  assert.equal(outcome, 'SAVED');
  const cardId = [...f.cards.keys()][0];
  const agreement = { id: 'deal-2', currency: 'NGN' };
  const calls: any[] = [];
  const deps = (over: Partial<ChargeDeps> = {}): ChargeDeps => ({ store: vault.store, table: 'vault', lockStore: locks.store, lockTable: 'locks', now: NOW, ...noHold,
    rateLimit: async () => true, newReference: () => 'b'.repeat(32),
    charge: async (r) => { calls.push(r); return { httpStatus: 200, status: 'success', chargeStatus: 'successful', message: null, needsAuth: false }; },
    verify: async () => ({ id: 'v3_88', status: 'successful', amount: 10_400, currency: 'NGN', reference: 'b'.repeat(32) }),
    settle: async () => undefined, ...over });
  return { vault, locks, f, cardId, agreement, calls, deps, pay: { agreement, amount: 10_400, gatewayFee: 410, cardId } };
}

test('a verified card payment gives brand, last four, expiry and country; nonsense gives nothing', () => {
  assert.deepEqual(cardFromVerified(verifiedRaw()), { token: TOKEN, last4: '8381', brand: 'MASTERCARD', expiryMonth: 9, expiryYear: 2032, issuerCountry: 'NG' });
  assert.equal(cardFromVerified({ card: { ...verifiedRaw().card, token: '' } }), null);
  assert.equal(cardFromVerified({ card: { ...verifiedRaw().card, expiry: '13/30' } }), null);
  assert.equal(cardFromVerified({ card: { ...verifiedRaw().card, last_4digits: '83' } }), null);
  assert.equal(cardFromVerified({}), null);
  assert.equal(cardExpired({ expiryMonth: 12, expiryYear: 2026 }, NOW), false);
  assert.equal(cardExpired({ expiryMonth: 11, expiryYear: 2026 }, NOW), true);
});

test('a card is saved only after the payment is verified and settled, and only when the buyer asked', async () => {
  const vault = memoryStore(), f = fakeClient(), ref = 'a'.repeat(32), txId = 'HOSTED-COL-' + ref;
  const opts = { store: vault.store, table: 'vault', now: NOW, fetchTransaction: async () => verifiedRaw() };
  f.txs.set(txId, { id: txId, agreementId: 'deal-1', reference: ref, owner: 'buyer', status: 'PENDING', flutterwaveId: 'hosted_' + ref, paymentMethodType: 'CARD' });
  // Not asked: nothing is kept even once paid.
  f.txs.get(txId).status = 'SUCCESSFUL'; f.txs.get(txId).flutterwaveId = 'v3_77';
  assert.equal(await saveCardAfterVerifiedCharge(f.client, txId, 'v3_77', opts), 'NOT_ASKED');
  // Asked, but the payment is still waiting: nothing is kept.
  await rememberSaveChoice('buyer', 'deal-1', ref, true, { store: vault.store, table: 'vault', now: NOW });
  f.txs.get(txId).status = 'PENDING';
  assert.equal(await saveCardAfterVerifiedCharge(f.client, txId, 'v3_77', opts), 'NOT_VERIFIED');
  f.txs.get(txId).status = 'SUCCESSFUL';
  // Flutterwave's own record decides: a failed charge, or one for another reference, saves nothing.
  assert.equal(await saveCardAfterVerifiedCharge(f.client, txId, 'v3_77', { ...opts, fetchTransaction: async () => verifiedRaw({ status: 'failed' }) }), 'NOT_VERIFIED');
  assert.equal(await saveCardAfterVerifiedCharge(f.client, txId, 'v3_77', { ...opts, fetchTransaction: async () => verifiedRaw({ tx_ref: 'c'.repeat(32) }) }), 'NOT_VERIFIED');
  // Another charge than the one that settled this payment saves nothing.
  assert.equal(await saveCardAfterVerifiedCharge(f.client, txId, 'v3_99', opts), 'NOT_VERIFIED');
  assert.equal(f.cards.size, 0);
  assert.equal(await saveCardAfterVerifiedCharge(f.client, txId, 'v3_77', opts), 'SAVED');
  const [row] = [...f.cards.values()];
  assert.equal(row.ownerId, 'buyer');
  assert.equal(row.last4, '8381');
  assert.equal(JSON.stringify(row).includes(TOKEN), false, 'the token is never on the app-readable row');
  const secret = vault.rows.get('CARD#' + row.id);
  assert.equal(secret.token, TOKEN);
  assert.equal(secret.ownerId, 'buyer');
  assert.equal(vault.rows.has('SAVEASK#' + ref), false, 'the choice is used once');
});

test('the same card saved twice is one card; its token is refreshed', async () => {
  const s = await savedSetup();
  const ref2 = 'd'.repeat(32), tx2 = 'HOSTED-COL-' + ref2;
  s.f.txs.set(tx2, { id: tx2, agreementId: 'deal-3', reference: ref2, owner: 'buyer', status: 'SUCCESSFUL', flutterwaveId: 'v3_90', paymentMethodType: 'CARD' });
  await rememberSaveChoice('buyer', 'deal-3', ref2, true, { store: s.vault.store, table: 'vault', now: NOW });
  const again = await saveCardAfterVerifiedCharge(s.f.client, tx2, 'v3_90', { store: s.vault.store, table: 'vault', now: NOW,
    fetchTransaction: async () => verifiedRaw({ id: 90, tx_ref: ref2, card: { ...verifiedRaw().card, token: 'flw-newer-token' } }) });
  assert.equal(again, 'UPDATED');
  assert.equal(s.f.cards.size, 1);
  assert.equal(s.vault.rows.get('CARD#' + s.cardId).token, 'flw-newer-token');
  // Another person with the very same card number pattern gets their own row.
  assert.notEqual(savedCardId('someone-else', { brand: 'MASTERCARD', last4: '8381', expiryMonth: 9, expiryYear: 2032 }), s.cardId);
});

test('the app is never given a token: list, offer and model rules', async () => {
  const s = await savedSetup();
  const list = await listSavedCards(s.f.client, 'buyer', NOW);
  assert.deepEqual(Object.keys(list[0]).sort(), ['brand', 'createdAt', 'expiryMonth', 'expiryYear', 'id', 'last4']);
  const offer = await savedCardsOffer(s.f.client, 'buyer', null, { now: NOW, ...noHold });
  assert.equal(JSON.stringify(offer).includes(TOKEN), false);
  assert.equal(offer.usable, true);
  assert.equal(offer.maxChargeNaira, 500_000);
  assert.deepEqual(await listSavedCards(s.f.client, 'stranger', NOW), []);
  // An expired card is not offered.
  s.f.cards.get(s.cardId).expiryYear = 2025;
  assert.deepEqual(await listSavedCards(s.f.client, 'buyer', NOW), []);
  // The app-readable model has no token, and only its owner may read it.
  const model = readFileSync(new URL('../../data/models/saved-card.ts', import.meta.url), 'utf8');
  const code = model.split('\n').filter(l => !l.trim().startsWith('*') && !l.trim().startsWith('/')).join('\n');
  assert.doesNotMatch(code, /token/i);
  assert.match(code, /allow\.ownerDefinedIn\('ownerId'\)\.identityClaim\('sub'\)\.to\(\['read'\]\)/);
  assert.doesNotMatch(code, /allow\.(authenticated|guest|publicApiKey|groups)\(/);
});

test('paying with a saved card charges the token with a normal payment reference; only the verify path marks it paid', async () => {
  const s = await savedSetup();
  let settled = '';
  const result = await payWithSavedCard(s.f.client, 'buyer', null, s.pay, s.deps({ settle: async (id) => { settled = id; } }));
  assert.equal(result.status, 'PAID');
  const [call] = s.calls;
  assert.match(call.reference, /^[0-9a-f]{32}$/, 'the same reference shape as the hosted page');
  assert.equal(call.token, TOKEN);
  assert.equal(call.amount, 10_400);
  assert.equal(call.currency, 'NGN');
  assert.equal(call.email, 'buyer@example.com');
  const tx = s.f.txs.get('HOSTED-COL-' + call.reference);
  assert.equal(tx.reference, call.reference, 'the webhook finds it by tx_ref');
  assert.equal(tx.flutterwaveId, 'hosted_' + call.reference, 'the verify path looks it up by reference');
  assert.equal(tx.paymentMethodType, 'CARD');
  assert.equal(settled, tx.id, 'handed to the existing verify path');
  assert.equal(tx.status, 'PENDING', 'never marked paid from the charge answer');
});

test('above the cap the buyer must use a new card', async () => {
  const s = await savedSetup();
  await assert.rejects(payWithSavedCard(s.f.client, 'buyer', null, { ...s.pay, amount: RULES.savedCards.maxChargeNaira + 1 }, s.deps()), /SAVED_CARD_OVER_LIMIT/);
  assert.equal(s.calls.length, 0);
  // At the cap itself a saved card still works.
  assert.equal((await payWithSavedCard(s.f.client, 'buyer', null, { ...s.pay, amount: RULES.savedCards.maxChargeNaira }, s.deps())).status, 'PAID');
});

test('no saved card while the account is under a security hold', async () => {
  const s = await savedSetup();
  const old = { DeviceKey: 'old', DeviceCreateDate: new Date(NOW - 30 * 86_400_000) }, fresh = { DeviceKey: 'new', DeviceCreateDate: new Date(NOW - 3_600_000) };
  const cases: [string, any][] = [
    ['LOCKED', { locked: async () => true }],
    ['PASSWORD_RESET', { resetAt: async () => NOW - 3_600_000 }],
    ['NEW_DEVICE', { devices: async () => [old, fresh] }],
    ['CHECK_FAILED', { devices: async () => { throw new Error('cognito down'); } }],
  ];
  for (const [reason, over] of cases) {
    assert.equal(await savedCardHold('buyer', 'new', { ...noHold, now: NOW, ...over }), reason);
    await assert.rejects(payWithSavedCard(s.f.client, 'buyer', 'new', s.pay, s.deps(over)), /SAVED_CARD_HELD/, reason);
    assert.equal((await savedCardsOffer(s.f.client, 'buyer', 'new', { ...noHold, now: NOW, ...over })).usable, false, reason);
  }
  // A reset more than a day ago, and the usual phone, are no hold.
  assert.equal(await savedCardHold('buyer', 'old', { ...noHold, now: NOW, resetAt: async () => NOW - 2 * 86_400_000, devices: async () => [old, fresh] }), null);
  assert.equal(s.calls.length, 0);
});

test('only the owner can use or delete a saved card; deleting removes the token', async () => {
  const s = await savedSetup();
  await assert.rejects(payWithSavedCard(s.f.client, 'thief', null, s.pay, s.deps()), /NOT_FOUND/);
  await assert.rejects(deleteSavedCard(s.f.client, 'thief', s.cardId, { store: s.vault.store, table: 'vault' }), /NOT_FOUND/);
  assert.equal(s.calls.length, 0);
  assert.ok(s.vault.rows.has('CARD#' + s.cardId));
  assert.deepEqual(await deleteSavedCard(s.f.client, 'buyer', s.cardId, { store: s.vault.store, table: 'vault' }), { removed: true, id: s.cardId });
  assert.equal(s.vault.rows.has('CARD#' + s.cardId), false);
  assert.equal(s.f.cards.size, 0);
  await assert.rejects(payWithSavedCard(s.f.client, 'buyer', null, s.pay, s.deps()), /NOT_FOUND/);
});

test('saved-card charges are rate limited', async () => {
  const s = await savedSetup();
  await assert.rejects(payWithSavedCard(s.f.client, 'buyer', null, s.pay, s.deps({ rateLimit: async () => false })), /RATE_LIMITED/);
  assert.equal(s.calls.length, 0);
});

test('a declined saved card frees the deal for a new card on Flutterwave’s page', async () => {
  const s = await savedSetup();
  const result = await payWithSavedCard(s.f.client, 'buyer', null, s.pay, s.deps({
    charge: async () => ({ httpStatus: 400, status: 'error', chargeStatus: null, message: 'Insufficient funds', needsAuth: false }),
    verify: async () => null,
  }));
  assert.equal(result.status, 'DECLINED');
  assert.equal(s.f.txs.get('HOSTED-COL-' + 'b'.repeat(32)).status, 'FAILED');
  assert.equal(s.locks.rows.has(hostedLockKey('deal-2').id), false);
  // The hosted page now opens for the same deal.
  const hosted = await lockedHostedCheckout(s.f.client, 'buyer', { agreementId: 'deal-2', amount: 10_400, currency: 'NGN', redirectUrl: 'https://x.test/p', customer: { email: 'b@x.test', name: 'B' } }, 410,
    { store: s.locks.store, table: 'locks', now: NOW, create: async () => 'https://checkout.flutterwave.com/pay/1' });
  assert.equal(hosted.link, 'https://checkout.flutterwave.com/pay/1');
});

test('after a declined card page, a saved card takes the next attempt; a pending saved card holds the page back', async () => {
  const s = await savedSetup();
  const request = { agreementId: 'deal-2', amount: 10_400, currency: 'NGN', redirectUrl: 'https://x.test/p', customer: { email: 'b@x.test', name: 'B' } };
  const hosted = await lockedHostedCheckout(s.f.client, 'buyer', request, 410, { store: s.locks.store, table: 'locks', now: NOW, create: async () => 'https://checkout.flutterwave.com/pay/1' });
  s.f.txs.get('HOSTED-COL-' + hosted.reference).status = 'FAILED';
  const result = await payWithSavedCard(s.f.client, 'buyer', null, s.pay, s.deps({ charge: async () => { throw new Error('timeout'); }, verify: async () => { throw new Error('timeout'); } }));
  assert.equal(result.status, 'CHECKING');
  assert.equal(s.locks.rows.get(hostedLockKey('deal-2', 1).id)?.state, 'SAVED_CARD');
  await assert.rejects(lockedHostedCheckout(s.f.client, 'buyer', request, 410, { store: s.locks.store, table: 'locks', now: NOW, create: async () => 'https://checkout.flutterwave.com/pay/2' }), /PAYMENT_CONFIRMATION_PENDING/);
});

test('a bank asking for an OTP cancels the attempt and sends the buyer to a new card', async () => {
  const s = await savedSetup();
  const result = await payWithSavedCard(s.f.client, 'buyer', null, s.pay, s.deps({
    charge: async () => ({ httpStatus: 200, status: 'success', chargeStatus: 'pending', message: 'Charge authorization required', needsAuth: true }),
    verify: async () => ({ id: 'v3_88', status: 'pending', reference: 'b'.repeat(32) }),
  }));
  assert.equal(result.status, 'NEEDS_AUTH');
  assert.equal(s.f.txs.get('HOSTED-COL-' + 'b'.repeat(32)).status, 'CANCELLED');
  assert.equal(s.locks.rows.has(hostedLockKey('deal-2').id), false);
});

test('an unanswered charge stays open: no second card payment until it is settled', async () => {
  const s = await savedSetup();
  const result = await payWithSavedCard(s.f.client, 'buyer', null, s.pay, s.deps({ charge: async () => { throw new Error('timeout'); }, verify: async () => { throw new Error('timeout'); } }));
  assert.equal(result.status, 'CHECKING');
  assert.equal(s.f.txs.get('HOSTED-COL-' + 'b'.repeat(32)).status, 'PENDING');
  await assert.rejects(payWithSavedCard(s.f.client, 'buyer', null, s.pay, s.deps({ newReference: () => 'e'.repeat(32) })), /PAYMENT_CONFIRMATION_PENDING/);
  await assert.rejects(lockedHostedCheckout(s.f.client, 'buyer', { agreementId: 'deal-2', amount: 10_400, currency: 'NGN', redirectUrl: 'https://x.test/p', customer: { email: 'b@x.test', name: 'B' } }, 410,
    { store: s.locks.store, table: 'locks', now: NOW, create: async () => 'https://checkout.flutterwave.com/pay/1' }), /PAYMENT_CONFIRMATION_PENDING/);
});

test('a foreign or expired saved card is refused for a charge', async () => {
  const s = await savedSetup();
  s.f.cards.get(s.cardId).issuerCountry = 'US';
  await assert.rejects(payWithSavedCard(s.f.client, 'buyer', null, s.pay, s.deps()), /SAVED_CARD_FOREIGN/);
  s.f.cards.get(s.cardId).issuerCountry = 'NG';
  s.f.cards.get(s.cardId).expiryYear = 2025;
  await assert.rejects(payWithSavedCard(s.f.client, 'buyer', null, s.pay, s.deps()), /SAVED_CARD_EXPIRED/);
  assert.equal(s.calls.length, 0);
});

test('a payment made with a saved card refunds through the existing refund path', async () => {
  // Once settled, a saved-card payment holds a v3_ charge id like any hosted card payment. The refund processors
  // (process-refund, process-payouts) verify that charge and call createRefund with it.
  const prevKey = process.env.FLW_V3_SECRET_KEY, prevFetch = globalThis.fetch;
  process.env.FLW_V3_SECRET_KEY = 'test-key';
  const seen: string[] = [];
  globalThis.fetch = (async (url: any, init?: any) => {
    seen.push(`${init?.method ?? 'GET'} ${String(url)}`);
    const body = String(url).endsWith('/verify')
      ? { data: { id: 88, status: 'successful', amount: 10_400, currency: 'NGN', tx_ref: 'b'.repeat(32), card: { country: 'NIGERIA NG', token: TOKEN } } }
      : { status: 'success', data: { id: 555, status: 'completed' } };
    return new Response(JSON.stringify(body), { status: 200 });
  }) as any;
  try {
    const s = await savedSetup();
    await payWithSavedCard(s.f.client, 'buyer', null, s.pay, s.deps());
    const { createFundingDeps } = await import('./funding-deps');
    const { createRefund } = await import('./flutterwave.client');
    const charge = await createFundingDeps(s.f.client, 'unused', 'sandbox').fetchCharge('v3_88');
    assert.equal(charge?.id, 'v3_88');
    assert.equal(JSON.stringify(charge).includes(TOKEN), false, 'charges kept for funding never carry the token');
    const refund = await createRefund({ chargeId: charge!.id!, amount: 10_000, reason: 'requested_by_customer', accessToken: 'unused', businessEnv: 'sandbox' });
    assert.deepEqual(refund, { data: { id: '555', status: 'completed' } });
    assert.ok(seen.includes('POST https://api.flutterwave.com/v3/transactions/88/refund'), seen.join(','));
  } finally {
    globalThis.fetch = prevFetch;
    if (prevKey === undefined) delete process.env.FLW_V3_SECRET_KEY; else process.env.FLW_V3_SECRET_KEY = prevKey;
  }
});

test('both verify paths save a card only after the payment has settled', () => {
  const webhook = readFileSync(new URL('../flutterwave-webhook/handler.ts', import.meta.url), 'utf8');
  const refresh = readFileSync(new URL('./collection-refresh.ts', import.meta.url), 'utf8');
  assert.ok(webhook.indexOf('db.saveCardIfAsked(') > webhook.indexOf('db.updatePaymentSuccess('));
  assert.ok(refresh.indexOf('saveCardAfterVerifiedCharge(client') > refresh.indexOf("settleFunding(client, tx.id, charge.id, undefined, 'SYSTEM:COLLECTION_REFRESH')"));
});
