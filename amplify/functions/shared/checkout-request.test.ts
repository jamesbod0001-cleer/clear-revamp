import test from 'node:test';
import assert from 'node:assert/strict';
import { checkoutRequestId, existingCheckout } from './checkout-request';
import { sellerPayoutDestination } from './seller-checkout';
const nonce='a1234567-1234-1234-1234-123456789012';
test('checkout nonce is stable and isolated per buyer, seller link and channel',()=>{
  const id=checkoutRequestId('buyer','LINK','link',nonce);
  assert.equal(id,checkoutRequestId('buyer','LINK','link',nonce.toUpperCase()));
  assert.notEqual(id,checkoutRequestId('other','LINK','link',nonce));
  assert.notEqual(id,checkoutRequestId('buyer','LINK','link2',nonce));
  assert.notEqual(id,checkoutRequestId('buyer','LISTING','link',nonce));
  assert.throws(()=>checkoutRequestId('buyer','LINK','link','bad'),/INVALID_REQUEST/);
});
test('resuming a deal requires the original owner and resource; a read error is not treated as absence',async()=>{
  const id=checkoutRequestId('buyer','LINK','link',nonce)!;
  const a={id,senderId:'buyer',initiatorId:'buyer',paymentLinkId:'link',status:'AWAITING_FUNDING'};
  const client=(result:any)=>({models:{Agreement:{get:async()=>result}}});
  assert.equal(await existingCheckout(client({data:a}),id,'buyer','LINK','link'),a);
  await assert.rejects(existingCheckout(client({data:a}),id,'other','LINK','link'),/CHECKOUT_UNAVAILABLE/);
  await assert.rejects(existingCheckout(client({data:a}),id,'buyer','LINK','other'),/CHECKOUT_UNAVAILABLE/);
  await assert.rejects(existingCheckout(client({errors:[{}]}),id,'buyer','LINK','link'),/CHECKOUT_UNAVAILABLE/);
});
test('payout selection never falls back to another bank during a read outage',async()=>{
  const rows=[{userId:'seller',accountNumber:'111',bankCode:'a',createdAt:'2025-01-01'},{userId:'seller',accountNumber:'222',bankCode:'b',createdAt:'2026-01-01'}];
  const client=(result:any)=>({models:{PayoutDestination:{payoutDestinationsByUser:async()=>({data:rows})},MainPayout:{get:async()=>result}}});
  await assert.rejects(sellerPayoutDestination(client({errors:[{}]}),'seller'),/CHECKOUT_UNAVAILABLE/);
  assert.equal((await sellerPayoutDestination(client({data:null}),'seller'))?.accountNumber,'222');
  assert.equal((await sellerPayoutDestination(client({data:rows[0]}),'seller'))?.accountNumber,'111');
});
