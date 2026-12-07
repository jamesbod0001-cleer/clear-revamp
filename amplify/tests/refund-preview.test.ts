import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { cancelAction, cancelOptions } from '../functions/shared/cancel';
import { refundBreakdown, refundGatewayFee, gatewayFeeFor } from '../functions/shared/rules';

function setup(gatewayFee: number | null) {
  const db = new FakeDb();
  const agreement = db.seed('Agreement', { id: 'a', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], currency: 'NGN', amount: 10000, disbursementType: 'ONE_TIME', status: 'FUNDED' });
  db.seed('Transaction', { id: 't', agreementId: 'a', status: 'SUCCESSFUL', amount: 10200, gatewayFee });
  return { db, agreement, client: db.client() };
}

test('the refund preview keeps the same payment fee the refund itself will keep', async () => {
  // The provider reported a fee below the standard rate (or none): the refund still keeps the standard fee.
  for (const stored of [0, 50, null, 200, 350]) {
    const { client, agreement } = setup(stored);
    const fee = refundGatewayFee(stored, agreement.amount);
    assert.equal(fee, Math.max(stored ?? 0, gatewayFeeFor(agreement.amount)));
    const real = refundBreakdown({ paid: 10200, gatewayFee: fee, reason: 'MUTUAL' });
    const shown = (await cancelOptions(client, agreement, 'buyer')).refundPreview.MUTUAL!;
    assert.equal(shown.refund, real.refund, `stored fee ${stored}`);
    assert.equal(shown.feeKept, real.feeKept);
  }
});

test('refund attempts are listed oldest first', async () => {
  const { db, client } = setup(200);
  db.seed('Refund', { id: 'REF-a-1', agreementId: 'a', amount: 10000, status: 'SUCCESSFUL', createdAt: '2026-11-03T10:00:00.000Z' });
  db.seed('Refund', { id: 'REF-a-0', agreementId: 'a', amount: 10000, status: 'FAILED', createdAt: '2026-11-02T10:00:00.000Z' });
  const r: any = await cancelAction(client, 'buyer', 'refundStatus', { agreementId: 'a' });
  assert.deepEqual(r.refunds.map((x: any) => x.status), ['FAILED', 'SUCCESSFUL']);
});
