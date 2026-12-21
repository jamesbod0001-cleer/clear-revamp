import test from 'node:test';
import assert from 'node:assert/strict';
import { commerceRequest, commerceTurn, type CommerceDeps } from './commerce-assistant';
import { WhatsAppAssistant, type AssistantDeps, type Incoming } from './assistant';
import type { WaSession } from './store';

const NOW = Date.parse('2026-12-15T10:00:00Z');
const storeA = { id:'store-a', ownerId:'seller-a', handle:'bella-fashion', name:'Bella Fashion', status:'LIVE', deliveryInfo:'Courier delivery', returnsInfo:'Contact us https://bad.example and 08061232210', hours:'9am to 5pm' };
const storeB = { id:'store-b', ownerId:'seller-b', handle:'phone-shop', name:'Phone Shop', status:'LIVE' };
const users = [{ id:'seller-a', kycTier:'NIN', accountStatus:'ACTIVE' }, { id:'seller-b', kycTier:'BUSINESS', accountStatus:'ACTIVE' }];
const dress = { id:'dress-1', ownerId:'seller-a', storefrontId:'store-a', title:'Black dress', price:35000, active:true,stock:2 };
const bag = { id:'bag-1', ownerId:'seller-a', storefrontId:'store-a',title:'Leather bag',price:45000,priceDropAmount:30000,priceDropEndsAt:'2026-12-20',active:true,stock:5 };
const phone = { id:'phone-1', ownerId:'seller-b', storefrontId:'store-b',title:'Phone',price:25000,active:true,stock:1 };
const sold = {...dress,id:'sold',title:'Sold dress',stock:0};
const inactive = {...dress,id:'inactive',title:'Inactive dress',active:false};
const bundle = {...dress,id:'bundle',title:'Bundle',bundleItems:[{listingId:'sold',quantity:1}]};
const deal = { id:'deal-1',shortCode:'TEST-0001',senderId:'buyer-a',recipientId:'seller-a',status:'FUNDED',activeShipmentId:'shipment-1',createdAt:'2026-12-01T12:00:00Z' };
const waiting = {...deal,id:'deal-2',shortCode:'TEST-0002',status:'AWAITING_FUNDING',activeShipmentId:null};
const other = {...deal,id:'other-1',shortCode:'OTHR-0001',senderId:'buyer-b',recipientId:'seller-b'};
const shipment = { id:'shipment-1',agreementId:'deal-1',buyerId:'buyer-a',sellerId:'seller-a',status:'IN_TRANSIT',lastPolledAt:'2026-12-15T08:00:00Z', trackingUrl:'https://evil.example',riderPhone:'08061232210', pickup:{address:'private'} };
const links = [
  {ownerId:'seller-a',handle:'bella-fashion',slug:'dress-1234',title:'Dress link',active:true,guardState:'LIVE'},
  {ownerId:'seller-b',handle:'phone-shop',slug:'phone-1234',title:'Unrelated phone link',active:true,guardState:'LIVE'},
  {ownerId:'seller-a',handle:'bella-fashion',slug:'blocked-1234',title:'Blocked link',active:true,guardState:'REVIEW'},
];
function fixture() {
  const calls: any[] = [];
  const shops = [structuredClone(storeA),structuredClone(storeB)];
  const inventory = [dress,bag,phone,sold,inactive,bundle];
  const db = {models:{
    Storefront:{ storefrontByHandle:async ({handle}:any) => {calls.push(['shop',handle]);return {data:shops.filter(s=>s.handle===handle)};}, storefrontByOwner:async ({ownerId}:any)=>({data:shops.filter(s=>s.ownerId===ownerId)}) },
    User:{get:async ({id}:any)=>({data:users.find(u=>u.id===id)})},
    // Deliberately mix another vendor's rows, to test server scope rather than trusting an index.
    Listing:{listingsByStorefront:async ({storefrontId}:any)=>{calls.push(['listings',storefrontId]);return {data:inventory};}},
    Agreement:{listAgreementByShortCode:async ({shortCode}:any)=>({data:[deal,waiting,other].filter(a=>a.shortCode===shortCode)}),
      agreementsBySellerAndDate:async ({recipientId}:any)=>{calls.push(['report',recipientId]);return {data:[deal,waiting,other,{...deal,id:'old-1',createdAt:'2026-11-01T00:00:00Z'}]};}},
    Shipment:{get:async ({id}:any)=>{calls.push(['shipment',id]);return {data:shipment};}},
    PaymentLink:{paymentLinksByOwner:async()=>({data:links})}
  }};
  const d:CommerceDeps = { client:db,base:'https://testing.cleerpayments.com',now:()=>NOW };
  const run=(text:string,uid:string|null=null,session:WaSession|null=null)=>commerceTurn(commerceRequest(text,session)!,uid,d);
  return {d,run,calls,shops,db};
}

test('seller context is explicit; unlinked buyer sees only selected seller, current sale price and known stock', async ()=>{
  const f=fixture();
  const a=await f.run('SHOP bella-fashion');
  assert.match(a.text,/Black dress.*₦35,000/);
  assert.match(a.text,/Leather bag.*₦30,000/);
  assert.doesNotMatch(a.text,/Phone|Sold dress|Inactive dress|Bundle/);
  assert.equal(a.session?.draft?.handle,'bella-fashion');
  const b=await f.run('PRODUCT bag under 35k',null,a.session);
  assert.match(b.text,/Leather bag/);assert.doesNotMatch(b.text,/Black dress|Phone/);
  const c=await f.run('SHOP phone-shop phone',null,a.session);
  assert.match(c.text,/Phone/);assert.doesNotMatch(c.text,/Black dress/);
  assert.equal(commerceRequest('I need a phone',null),null);
  assert.match((await f.run('PRODUCT dress under not-money',null,a.session)).text,/valid budget/);
  const faq=await f.run('returns',null,a.session);
  assert.doesNotMatch(faq.text,/bad.example|08061232210/);
});
test('AI returns only eligible seller-scoped choices and cannot override budget or fabricate URLs', async ()=>{
  const f=fixture();
  f.d.rank=async (_query,choices)=>{
    assert.equal(choices.length,1); assert.equal(choices[0].title,'Leather bag');
    return [99,0,0,-1,1];
  };
  const a=await f.run('SHOP bella-fashion gift for brother budget is 30k');
  assert.match(a.text,/Possible suggestions/);assert.match(a.text,/Leather bag/);assert.doesNotMatch(a.text,/Black dress|Phone/);
  f.d.rank=async()=>{throw Error('model offline');};
  assert.match((await f.run('SHOP bella-fashion surprise gift')).text,/No matching/);
});
test('public paused shop, private commands for unknown buyer, exact authorization and shipment links', async ()=>{
  const f=fixture();
  f.shops[0].status='PAUSED';
  assert.match((await f.run('SHOP bella-fashion')).text,/not available/);
  assert.match((await f.run('TRACK TEST-0001')).text,/Connect your Cleer/);
  assert.match((await f.run('TRACK TEST-0001','buyer-b')).text,/couldn’t find/);
  assert.equal(f.calls.filter(x=>x[0]==='shipment').length,0);
  const good=await f.run('TRACK TEST-0001','buyer-a');
  assert.match(good.text,/In transit/);assert.match(good.text,/2026-12-15T08:00:00/);
  assert.doesNotMatch(good.text,/evil.example|08061232210|private/);
  assert.match((await f.run('STATUS TEST-0001','seller-a')).text,/Paid · held safely/);
  f.db.models.Shipment.get=async()=>({data:{...shipment,buyerId:'buyer-b'}});
  assert.match((await f.run('TRACK TEST-0001','buyer-a')).text,/couldn’t check/);
});
test('seller reports, low stock and open payment links only use their own records',async()=>{
  const f=fixture();
  const report=await f.run('SALES REPORT','seller-a');
  assert.match(report.text,/Deals: 2/);assert.match(report.text,/Awaiting acceptance\/payment: 1/);assert.match(report.text,/Funded\/in progress: 1/);
  assert.match(report.text,/not bank balances, cash received, revenue or profit/);
  const stock=await f.run('LOW STOCK','seller-a');
  assert.match(stock.text,/Black dress: 2/);assert.doesNotMatch(stock.text,/Phone|Inactive/);
  const pay=await f.run('MY LINKS','seller-a');
  assert.match(pay.text,/dress-1234/);assert.doesNotMatch(pay.text,/phone-1234|blocked-1234/);
});
test('seller promotion and follow-up drafts are read-only and use actual links, not model claims',async()=>{
  const f=fixture();f.d.tone=async()=> 'friendly';
  const p=await f.run('DRAFT PROMO leather bag','seller-a');
  assert.match(p.text,/“Hi! Leather bag, ₦30,000 is in stock now\. Order here and pay safely through Cleer: https:\/\/testing\.cleerpayments\.com\/s\/bella-fashion\?listing=bag-1”/);assert.match(p.text,/Nothing is posted until you share it yourself/);assert.equal(p.session?.step,'promo_draft');
  assert.match((await f.run('DRAFT PROMO phone','seller-a')).text,/unique item/);
  assert.match((await f.run('FOLLOW UP TEST-0002','seller-b')).text,/couldn’t find/);
  assert.match((await f.run('FOLLOW UP TEST-0001','seller-a')).text,/not waiting/);
  assert.match((await f.run('FOLLOW UP TEST-0002','seller-a')).text,/not sent/);
});
test('pagination partial and API failure do not masquerade as complete information',async()=>{
  const f=fixture();let i=0;
  f.db.models.Agreement.agreementsBySellerAndDate=async()=>({data:[deal],nextToken:String(++i)} as any);
  assert.match((await f.run('SALES REPORT','seller-a')).text,/Partial report/);
  f.db.models.Agreement.agreementsBySellerAndDate=async()=>{throw Error('private');};
  assert.match((await f.run('SALES REPORT','seller-a')).text,/couldn’t check/);
});
test('shared assistant routes public catalog without login, preserves scope, gates private actions, and respects rate limits',async()=>{
  const f=fixture();let session:WaSession|null=null;let userId:string|null=null;let allowed=true;const sent:any[]=[];
  const d:AssistantDeps={
    store:{claim:async()=>true,link:async()=>userId?{userId,linkedAt:''}:null,linkNumber:async()=>'',newLinkToken:async()=>'',unlinkNumber:async()=>{},session:async()=>session,saveSession:async(_n,s)=>{session=s;},clearSession:async()=>{session=null;}},
    threads:{thread:async()=>({status:'AI'}),reply:async r=>sent.push(r),setAssistantState:async()=>{}},
    deals:async()=>[],deal:async()=>null,act:async()=>{throw Error('must not write');},limit:async name=>name==='waCommerce'?allowed:true,webBase:f.d.base,
    commerce:(r,u)=>commerceTurn(r,u,f.d),
  };
  let i=0;const send=(text:string)=>new WhatsAppAssistant(d).handle({messageId:String(++i),threadId:'t',number:'+2348021234567',name:'Test',text});
  await send('SHOP bella-fashion'); assert.match(sent.at(-1).text,/Black dress/);
  await send('PRODUCT bag'); assert.match(sent.at(-1).text,/Leather bag/);
  await send('SALES REPORT'); assert.match(sent.at(-1).text,/Connect your/);
  userId='seller-a'; await send('SALES REPORT');assert.match(sent.at(-1).text,/Deals: 2/);
  allowed=false;await send('SHOP phone-shop');assert.match(sent.at(-1).text,/Too many requests/);
});

test('natural questions remain bound to a selected seller and never become marketplace searches', () => {
  const session:WaSession = {step:'shop_scope',draft:{handle:'bella-fashion'}};
  assert.deepEqual(commerceRequest('Do you have a dress?',session),{kind:'shop',handle:'bella-fashion',query:'a dress'});
  assert.deepEqual(commerceRequest('How much is delivery?',session),{kind:'shop',handle:'bella-fashion',query:'',faq:'delivery'});
  assert.equal(commerceRequest('How much is a dress?',null),null);
  assert.equal(commerceRequest('STOP',session),null);
});

test('seller onboarding guidance requires a connected account and is scoped to the seller',async()=>{
  const f=fixture();
  assert.match((await f.run('SETUP SHOP')).text,/Connect your Cleer/);
  const result=await f.run('i wan sell','seller-a');
  assert.match(result.text,/Your seller setup/);
  assert.match(result.text,/dispatch area/);
  assert.doesNotMatch(result.text,/Phone Shop|Unrelated phone link/);
  const scope:WaSession={step:'shop_scope',draft:{handle:'bella-fashion'}};
  assert.deepEqual(commerceRequest('una get bag?',scope),{kind:'shop',handle:'bella-fashion',query:'bag'});
  assert.equal(commerceRequest('una get bag?',null),null);
});
