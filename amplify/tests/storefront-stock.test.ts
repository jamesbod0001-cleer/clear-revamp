import test from 'node:test';
import assert from 'node:assert/strict';
import { GetCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import { FakeDb } from '../test-support/fake-backend';
import { storefrontStockStore } from '../functions/shared/storefront-stock';
import { settleFunding } from '../functions/shared/payment-settlement';
import { refundBreakdown } from '../functions/shared/rules';

test('two verified payments for the last unit can fund only one order', async () => {
  const db = new FakeDb();
  db.seed('Listing', { id: 'item', active: true, stock: 2 });
  for (const id of ['first', 'second']) {
    db.seed('Agreement', {
      id, status: 'AWAITING_FUNDING', storefrontListingId: 'item', storefrontQuantity: 2,
      initiatorRole: 'SENDER', acceptedAt: new Date().toISOString(), disbursementType: 'ONE_TIME',
    });
    db.seed('Transaction', { id: `tx-${id}`, agreementId: id, status: 'PENDING' });
  }

  const stock = storefrontStockStore(async command => {
    if (command instanceof GetCommand) {
      return { Item: structuredClone(db.table('Listing').get(command.input.Key!.id)) };
    }
    assert.ok(command instanceof TransactWriteCommand);
    const [agreement, listing] = command.input.TransactItems!;
    const update = agreement.Update!;
    const a = db.table('Agreement').get(update.Key!.id)!;
    const l = db.table('Listing').get('item')!;
    const comparison = listing.Update ?? listing.ConditionCheck!;
    if (a.status !== update.ExpressionAttributeValues![':old'] ||
        l.stock !== comparison.ExpressionAttributeValues![':stock']) {
      throw new Error('Conditional race');
    }
    if (listing.Update) l.stock = listing.Update.ExpressionAttributeValues![':remaining'];
    for (const [alias, field] of Object.entries(update.ExpressionAttributeNames!)) {
      if (alias.startsWith('#f')) a[field] = update.ExpressionAttributeValues![alias.replace('#f', ':v')];
    }
  }, 'Agreement', 'Listing');
  const client = { ...db.client(), storefrontStock: stock };
  const settle = (id: string) => settleFunding(client, `tx-${id}`, `charge-${id}`);
  const simultaneous = await Promise.allSettled([settle('first'), settle('second')]);
  assert.equal(simultaneous.filter(r => r.status === 'fulfilled').length, 1);
  assert.equal(db.rows('Listing')[0].stock, 0);

  const failed = simultaneous[0].status === 'rejected' ? 'first' : 'second';
  const successful = failed === 'first' ? 'second' : 'first';
  const loser = await settle(failed);
  assert.equal(loser.agreement.status, 'CANCELLED');
  assert.equal(loser.agreement.cancelReason, 'STOCK_UNAVAILABLE');
  assert.equal(loser.late, false);

  // Provider retries resume or acknowledge the same projection without a second stock deduction.
  assert.equal((await settle(failed)).late, false);
  assert.equal((await settle(successful)).agreement.status, 'IN_PROGRESS');
  assert.equal(db.rows('Listing')[0].stock, 0);
  // No debts: the payment fee stays out of the refund to the buyer who lost the last unit, and the shop owes nothing.
  const soldOut = refundBreakdown({ paid: 5100, gatewayFee: 100, reason: 'STOCK_UNAVAILABLE' });
  assert.deepEqual([soldOut.refund, soldOut.feeKept, soldOut.recoverFromSeller], [5000, 100, 0]);
});

test('released new orders count units once and never deduct reserved stock again', async () => {
  let marker: string | undefined;
  let transactions = 0;
  const stock = storefrontStockStore(async command => {
    if (command instanceof GetCommand) return {
      Item: command.input.TableName === 'Agreement'
        ? { status: 'RELEASED', storefrontSaleCountedAt: marker }
        : { stock: 5, soldCount: 0 },
    };
    const [agreement, listing] = command.input.TransactItems!;
    transactions++;
    assert.equal(listing.Update!.ExpressionAttributeValues![':quantity'], 2);
    assert.match(listing.Update!.UpdateExpression!, /ADD soldCount/);
    assert.doesNotMatch(listing.Update!.UpdateExpression!, /stock/);
    marker = agreement.Update!.ExpressionAttributeValues![':now'];
  }, 'Agreement', 'Listing');
  const order = { id: 'order', storefrontListingId: 'item', storefrontQuantity: 2 };
  await stock.countSale(order);
  await stock.countSale(order);
  assert.equal(transactions, 1);
});

test('verified payments after an appointment starts are refunded less the payment fee, even after the expiry sweep', async () => {
  const db = new FakeDb();
  for (const status of ['AWAITING_FUNDING', 'CANCELLED']) {
    db.seed('Agreement', { id: status, status, cancelReason: status === 'CANCELLED' ? 'PAY_EXPIRED' : undefined,
      storefrontListingId: 'slot', storefrontQuantity: 1, initiatorRole: 'SENDER', acceptedAt: '2025-01-01T00:00:00Z',
      bookingStartsAt: '2025-01-02T00:00:00Z', disbursementType: 'ONE_TIME' });
    db.seed('Transaction', { id: `tx-${status}`, agreementId: status, status: 'PENDING' });
    const client = { ...db.client(), storefrontStock: { settle: () => { throw new Error('Expired bookings never consume a slot'); } } };
    const result = await settleFunding(client, `tx-${status}`, `charge-${status}`);
    assert.equal(result.agreement.status, 'CANCELLED');
    assert.equal(result.agreement.cancelReason, 'BOOKING_EXPIRED');
    assert.equal(result.late, false);
    if (status === 'CANCELLED') assert.ok(result.agreement.refundRequestedAt);
  }
  // The buyer paid after the slot had started: the payment fee is not returned and no seller is charged.
  const b = refundBreakdown({ paid: 5100, gatewayFee: 100, reason: 'BOOKING_EXPIRED' });
  assert.deepEqual([b.refund, b.feeKept, b.recoverFromSeller], [5000, 100, 0]);
});

test('confirmed full cancellation refunds restore tracked stock once; pending, partial and expired slots are ignored', async () => {
  const a: Record<string, any> = { id: 'order', status: 'CANCELLED', cancelReason: 'SELLER_CANCEL', currency: 'NGN',
    storefrontStockReserved: true, storefrontListingId: 'item', storefrontQuantity: 2 };
  const listing = { stock: 0 };
  let writes = 0;
  const stock = storefrontStockStore(async command => {
    if (command instanceof GetCommand) return { Item: structuredClone(command.input.TableName === 'Agreement' ? a : listing) };
    const [agreement, item] = command.input.TransactItems!;
    if (a.storefrontStockRestoredAt) throw new Error('Already restored');
    a.storefrontStockRestoredAt = agreement.Update!.ExpressionAttributeValues![':now'];
    listing.stock = item.Update!.ExpressionAttributeValues![':restored'];
    writes++;
  }, 'Agreement', 'Listing');
  const r = { status: 'SUCCESSFUL', agreementId: 'order', cancelReason: 'SELLER_CANCEL', currency: 'NGN', amount: 1000, paidAmount: 1020 };
  await stock.restoreAfterRefund({ ...r, status: 'PENDING' });
  await stock.restoreAfterRefund(r);
  a.bookingStartsAt = '2025-01-01T10:00:00Z';
  await stock.restoreAfterRefund({ ...r, amount: 1020 });
  assert.equal(writes, 0);
  delete a.bookingStartsAt;
  await Promise.all([stock.restoreAfterRefund({ ...r, amount: 1020 }), stock.restoreAfterRefund({ ...r, amount: 1020 })]);
  assert.equal(writes, 1);
  assert.equal(listing.stock, 2);
});
