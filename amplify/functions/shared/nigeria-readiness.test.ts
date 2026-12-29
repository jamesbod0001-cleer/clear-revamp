import test from 'node:test';
import assert from 'node:assert/strict';
import {consume,enqueue,inboxKey,stopMessage,type InboxEvent} from '../vendor-ai/inbox';
import type {Store,Row} from '../vendor-ai/store';
import {lockedHostedCheckout} from './hosted-checkout-lock';
import {sweepPendingCollections} from './pending-collection-sweep';
import {disputeTriage} from './dispute-triage';
import {deliveryFollowups} from './delivery-followup';
const event:InboxEvent={kind:'message',owner:'seller',message:{id:'wamid.1',accountId:'1',phoneId:'2',address:'+2348031234567',text:'shoes',at:'2026-12-15T00:00:00Z'}};
function inbox(){
  const rows=new Map<string,Row>();
  const id=(k:any)=>k.pk+'|'+k.sk;
  const store:Store={get:async k=>rows.get(id(k)),list:async()=>({rows:[],partial:false}),commit:async cs=>{
    if(cs.some(c=>rows.get(id(c.key))?.v!==c.before?.v))return false;
    for(const c of cs)if(c.after)rows.set(id(c.key),{...c.after,v:(c.before?.v??0)+1} as Row);
    return true;
  }};
  return store;
}
test('durable vendor intake deduplicates; failure retains work and successful replay scrubs body',async()=>{
  const store=inbox(), key=inboxKey(event);
  await Promise.all([enqueue(store,event),enqueue(store,event)]);
  assert.equal((await store.get(key))?.v,1);
  await assert.rejects(consume(store,key,async()=>{throw Error('provider unavailable');}));
  assert.ok((await store.get(key))?.event);
  let handled=0;
  await consume(store,key,async()=>{handled++;});
  await consume(store,key,async()=>{handled++;});
  assert.equal(handled,1);assert.equal((await store.get(key))?.event,undefined);
  assert.notDeepEqual(key,inboxKey({...event,owner:'other'}));
  assert.ok(stopMessage('STOP!'));assert.ok(!stopMessage('PRODUCT stop'));
});
function paymentFixture(){
  const rows=new Map<string,any>(),txs=new Map<string,any>();
  const store={send:async(c:any)=>{
    const i=c.input,k=i.Key?.id??i.Item?.id;
    if(c.constructor.name==='GetCommand')return {Item:rows.get(k)};
    if(c.constructor.name==='PutCommand'){if(rows.has(k))throw Error('exists');rows.set(k,i.Item);return {};}
    if(c.constructor.name==='UpdateCommand'){rows.set(k,{...rows.get(k),state:'READY',link:i.ExpressionAttributeValues[':link']});return {};}
    throw Error('unexpected');
  }};
  const client={models:{Transaction:{transactionsByAgreement:async()=>({data:[...txs.values()]}),create:async(t:any)=>{txs.set(t.id,t);return {data:t}},get:async({id}:any)=>({data:txs.get(id)})}},
    // moneyUpdate: a conditional update on the status the attempt had.
    graphql:async({variables:{input,condition}}:any)=>{const t=txs.get(input.id);if(!t||t.status!==condition.status.eq)return {data:{updateTransaction:null}};txs.set(input.id,{...t,...input});return {data:{updateTransaction:{id:input.id}}};}};
  const request={agreementId:'deal',amount:5000,currency:'NGN',redirectUrl:'https://testing.cleerpayments.com/pay',customer:{email:'buyer@example.com',name:'Buyer'}};
  return {store,client,request,rows,txs};
}
test('hosted page retry returns same verified pending attempt without calling provider again',async()=>{
  const f=paymentFixture();let calls=0;
  const opts={store:f.store,table:'t',create:async()=>{calls++;return 'https://checkout.flutterwave.com/v3/hosted/pay/test';}};
  const a=await lockedHostedCheckout(f.client,'buyer',f.request,100,opts);
  const b=await lockedHostedCheckout(f.client,'buyer',f.request,100,opts);
  assert.deepEqual(a,b);assert.equal(calls,1);assert.equal(f.txs.size,1);
  await assert.rejects(lockedHostedCheckout(f.client,'other',f.request,100,opts),/PAYMENT_CONFIRMATION_PENDING/);
  await assert.rejects(lockedHostedCheckout(f.client,'buyer',{...f.request,amount:6000},100,opts),/PAYMENT_CONFIRMATION_PENDING/);
});
test('ambiguous hosted provider error never creates a second payment attempt or marks pending failed',async()=>{
  const f=paymentFixture();let calls=0;
  const opts={store:f.store,table:'t',create:async()=>{calls++;throw Error('timeout');}};
  await assert.rejects(lockedHostedCheckout(f.client,'buyer',f.request,100,opts),/PAYMENT_CONFIRMATION_PENDING/);
  await assert.rejects(lockedHostedCheckout(f.client,'buyer',f.request,100,opts),/PAYMENT_CONFIRMATION_PENDING/);
  assert.equal(calls,1);assert.equal([...f.txs.values()][0].status,'PENDING');
});
test('recent payment reconciler is bounded and ignores unrelated or non-pending records',async()=>{
  const now=Date.parse('2026-12-15T12:00:00Z'),checked:string[]=[];
  const client={models:{Transaction:{transactionsByStatusAndDate:async()=>({data:[{id:'pending',status:'PENDING',createdAt:'2026-12-15T11:00:00Z'},{id:'done',status:'SUCCESSFUL',createdAt:'2026-12-15T11:00:00Z'}],nextToken:'more'})}}};
  assert.deepEqual(await sweepPendingCollections(client,async id=>{checked.push(id)},now),{checked:1,failed:0,partial:true});
  assert.ok(checked.every(id=>id==='pending'));
});
test('dispute triage prioritizes conflicting delivery records without deciding a refund',()=>{
  assert.equal(disputeTriage('item_not_received',5000,false,{status:'DELIVERED'}).priority,'HIGH');
  assert.equal(disputeTriage('damaged',5000,false,{status:'IN_TRANSIT'}).priority,'NORMAL');
  assert.equal(disputeTriage('other',5000,false,{issueOpenAt:'now'}).priority,'HIGH');
});
test('delivery followup is scoped and never sends for closed or mismatched deals',async()=>{
  const s={id:'s',agreementId:'a',buyerId:'b',sellerId:'v',status:'IN_TRANSIT',createdAt:'2026-12-12T00:00:00Z'};
  const d={id:'a',activeShipmentId:'s',senderId:'b',recipientId:'v',status:'FUNDED'};
  const seen=new Set<string>();
  const client={models:{Shipment:{shipmentsByStatus:async({status}:any)=>({data:status==='IN_TRANSIT'?[s]:[]}),get:async()=>({data:s})},Agreement:{get:async()=>({data:d})},Activity:{get:async({id}:any)=>({data:seen.has(id)?{}:null})}}};
  const notify=async(...args:any[])=>{seen.add(args[8]);return null;};
  const now=Date.parse('2026-12-15T00:00:00Z');
  assert.equal(await deliveryFollowups(client,now,notify),2);
  assert.equal(await deliveryFollowups(client,now,notify),0);
  d.status='DISPUTED';assert.equal(await deliveryFollowups(client,now,notify),0);
});

test('existing unresolved payment before upgrade prevents a new hosted page',async()=>{
  const f=paymentFixture();f.txs.set('legacy',{id:'legacy',agreementId:'deal',status:'PENDING'});
  let calls=0;
  await assert.rejects(lockedHostedCheckout(f.client,'buyer',f.request,100,{store:f.store,table:'t',create:async()=>{calls++;return 'https://checkout.flutterwave.com/pay';}}),/OTHER_PAYMENT_STARTED/);
  assert.equal(calls,0);
});

const HOUR=3_600_000,T0=Date.parse('2026-12-29T10:00:00Z');
const page=(n:number)=>async()=>`https://checkout.flutterwave.com/v3/hosted/pay/${n}`;
test('a declined card can be tried again: the failed attempt is superseded and a new page made',async()=>{
  const f=paymentFixture();
  const first=await lockedHostedCheckout(f.client,'buyer',f.request,100,{store:f.store,table:'t',now:T0,create:page(1)});
  f.txs.set('HOSTED-COL-'+first.reference,{...f.txs.get('HOSTED-COL-'+first.reference),status:'FAILED'});
  const second=await lockedHostedCheckout(f.client,'buyer',f.request,100,{store:f.store,table:'t',now:T0+60_000,create:page(2)});
  assert.notEqual(second.reference,first.reference);
  assert.equal(second.link,'https://checkout.flutterwave.com/v3/hosted/pay/2');
  const old=f.txs.get('HOSTED-COL-'+first.reference);
  assert.equal(old.status,'CANCELLED');assert.equal(old.lastUpdatedBy,'SYSTEM:SUPERSEDED_CHECKOUT','a late success is refunded, never counted');
  const again=await lockedHostedCheckout(f.client,'buyer',f.request,100,{store:f.store,table:'t',now:T0+120_000,create:page(3)});
  assert.equal(again.link,second.link,'the new page is reused while it is good');
});
test('a card page more than 6 hours old is replaced; a younger one is kept',async()=>{
  const f=paymentFixture();
  const first=await lockedHostedCheckout(f.client,'buyer',f.request,100,{store:f.store,table:'t',now:T0,create:page(1)});
  await assert.rejects(lockedHostedCheckout(f.client,'buyer',{...f.request,amount:6000},100,{store:f.store,table:'t',now:T0+HOUR,create:page(2)}),/PAYMENT_CONFIRMATION_PENDING/,'a changed amount waits while the first page can still pay');
  const later=await lockedHostedCheckout(f.client,'buyer',f.request,100,{store:f.store,table:'t',now:T0+7*HOUR,create:page(2)});
  assert.notEqual(later.reference,first.reference);
  assert.equal(f.txs.get('HOSTED-COL-'+first.reference).lastUpdatedBy,'SYSTEM:SUPERSEDED_CHECKOUT');
});
test('a bank transfer holds card back for 6 hours, then is superseded',async()=>{
  const f=paymentFixture();
  f.txs.set('COL-x',{id:'COL-x',agreementId:'deal',status:'PENDING',createdAt:new Date(T0).toISOString(),paymentMethodType:'BANK_TRANSFER'});
  await assert.rejects(lockedHostedCheckout(f.client,'buyer',f.request,100,{store:f.store,table:'t',now:T0+HOUR,create:page(1)}),/OTHER_PAYMENT_STARTED/);
  const card=await lockedHostedCheckout(f.client,'buyer',f.request,100,{store:f.store,table:'t',now:T0+7*HOUR,create:page(1)});
  assert.equal(card.link,'https://checkout.flutterwave.com/v3/hosted/pay/1');
  assert.equal(f.txs.get('COL-x').lastUpdatedBy,'SYSTEM:SUPERSEDED_CHECKOUT');
});
test('a paid deal gets no card page, and a claim still running is never doubled',async()=>{
  const f=paymentFixture();
  f.txs.set('COL-paid',{id:'COL-paid',agreementId:'deal',status:'SUCCESSFUL'});
  await assert.rejects(lockedHostedCheckout(f.client,'buyer',f.request,100,{store:f.store,table:'t',now:T0,create:page(1)}),/ALREADY_PAID/);
  const g=paymentFixture();let calls=0;
  // The first request claimed attempt 0 and stopped before writing its payment record.
  await assert.rejects(lockedHostedCheckout(g.client,'buyer',g.request,100,{store:g.store,table:'t',now:T0,create:async()=>{throw Error('timeout');}}));
  g.txs.clear();
  await assert.rejects(lockedHostedCheckout(g.client,'buyer',g.request,100,{store:g.store,table:'t',now:T0+30_000,create:async()=>{calls++;return 'https://checkout.flutterwave.com/x';}}),/PAYMENT_CONFIRMATION_PENDING/);
  assert.equal(calls,0,'no second page while the first request may still be running');
  const later=await lockedHostedCheckout(g.client,'buyer',g.request,100,{store:g.store,table:'t',now:T0+5*60_000,create:async()=>{calls++;return 'https://checkout.flutterwave.com/x';}});
  assert.equal(calls,1);assert.ok(later.link);
});
