import test from 'node:test';
import assert from 'node:assert/strict';
import { VendorService } from '../vendor-ai/service';
import { GraphMeta, OFFER, type Binding, type Kind } from '../vendor-ai/meta';
import type { Store, Row, Key, Change } from '../vendor-ai/store';
class Memory implements Store {
  rows=new Map<string,Row>();
  private k(k:Key){return k.pk+'|'+k.sk;}
  async get(k:Key){return structuredClone(this.rows.get(this.k(k)));}
  async list(pk:string,prefix:string,limit:number,until?:string){
    const rows=[...this.rows.values()].filter(r=>r.pk===pk&&r.sk.startsWith(prefix)&&(!until||r.sk<=until)).sort((a,b)=>a.sk.localeCompare(b.sk));
    return {rows:structuredClone(rows.slice(0,limit)),partial:rows.length>limit};
  }
  async commit(changes:Change[]){
    assert.equal(new Set(changes.map(c=>this.k(c.key))).size,changes.length);
    if(changes.some(c=>this.rows.get(this.k(c.key))?.v!==c.before?.v))return false;
    for(const c of changes){if(c.check)continue;if(!c.after)this.rows.delete(this.k(c.key));else this.rows.set(this.k(c.key),structuredClone({...c.after,...c.key,v:(c.before?.v??0)+1}));}
    return true;
  }
}
const START=Date.parse('2026-12-15T09:00:00Z'), A='seller-a', B='seller-b', PHONE='+2348011111111', OTHER='+2348022222222', BUYER='+2348033333333';
function fixture(){
  let now=START,mid=0,sent:any[]=[],failSend=false,templateOK=true;
  const shops=[{id:'shop-a',ownerId:A,handle:'bella-shop',status:'LIVE',name:'Bella',whatsapp:PHONE},{id:'shop-b',ownerId:B,handle:'other-shop',status:'LIVE',name:'Other',whatsapp:OTHER}];
  const users=[{id:A,kycTier:'NIN'},{id:B,kycTier:'NIN'},{id:'buyer-a',phoneNumber:BUYER,isPhoneVerified:true}];
  const items=[{id:'dress-a',ownerId:A,storefrontId:'shop-a',title:'Blue dress',active:true,stock:3,price:20000},{id:'phone-b',ownerId:B,storefrontId:'shop-b',title:'Red phone',active:true,stock:5,price:40000}];
  const deals=[{id:'deal-a',shortCode:'AAAA-1111',senderId:'buyer-a',recipientId:A,status:'AWAITING_FUNDING',currency:'NGN',amount:20000,createdAt:new Date(START-1000).toISOString(),fundedAt:null as string|null},{id:'deal-b',shortCode:'BBBB-2222',senderId:'buyer-a',recipientId:B,status:'RELEASED',currency:'NGN',amount:900000,createdAt:new Date(START-1000).toISOString(),fundedAt:new Date(START-1000).toISOString()}];
  const db=new Memory(),data={models:{
    Storefront:{storefrontByOwner:async({ownerId}:any)=>({data:shops.filter(s=>s.ownerId===ownerId)}),storefrontByHandle:async({handle}:any)=>({data:shops.filter(s=>s.handle===handle)})},
    User:{get:async({id}:any)=>({data:users.find(u=>u.id===id)})},
    Listing:{get:async({id}:any)=>({data:items.find(l=>l.id===id)}),listingsByStorefront:async()=>({data:items})},
    Agreement:{listAgreementByShortCode:async({shortCode}:any)=>({data:deals.filter(a=>a.shortCode===shortCode)}),agreementsBySellerAndDate:async()=>({data:deals})}
  }};
  const meta={verifyNumber:async(a:string,p:string)=>p==='111'?PHONE:OTHER,verifyTemplate:async(_a:string,_k:Kind)=>{if(!templateOK)throw Error('template missing');},
    send:async(b:Binding,to:string,cb:string,body:any)=>{sent.push({owner:b.ownerId,phoneId:b.phoneId,to,cb,body});if(failSend)throw Error('network timeout');return 'wamid.'+sent.length;}};
  const s=new VendorService(db,data,meta,'https://test.cleer.example',()=>now,'999');
  const op=(action:string,p:any={})=>s.operator(action,{reason:'Authorized test operation',...p});
  const connect=async(owner=A)=>{const a=owner===A;await s.seller(owner,'requestConnection',{accountId:a?'101':'202',phoneId:a?'111':'222',displayPhone:a?PHONE:OTHER});await op('activate',{ownerId:owner});};
  const msg=(text:string,opts:any={})=>({id:'wamid.in'+(++mid),accountId:'101',phoneId:'111',address:BUYER,text,at:new Date(now).toISOString(),...opts});
  const inbound=(text:string,opts:any={})=>s.inbound(msg(text,opts));
  const draft=async(kind:Kind='OFFER',owner=A,due=now+120000)=>(await s.seller(owner,'draft',{kind,listingId:'dress-a',dealCode:'AAAA-1111',dueAt:new Date(due).toISOString()})) as any;
  const templates=()=>sent.filter(x=>x.body.kind);
  return {db,s,op,connect,msg,inbound,draft,templates,shops,items,deals,sent,clock:(n:number)=>{now+=n;},fail:()=>{failSend=true;},noTemplate:()=>{templateOK=false;}};
}
test('vendor onboarding requires verified seller storefront, matching phone, operator and excludes central line',async()=>{
  const f=fixture();
  await assert.rejects(f.s.seller(A,'requestConnection',{accountId:'101',phoneId:'999',displayPhone:PHONE}),/INVALID_CONNECTION/);
  await assert.rejects(f.s.seller(A,'requestConnection',{accountId:'101',phoneId:'111',displayPhone:OTHER}),/STORE_PHONE_MISMATCH/);
  await f.s.seller(A,'requestConnection',{accountId:'101',phoneId:'111',displayPhone:PHONE});
  assert.equal(await f.s.bindingFor('101','111'),null);
  await assert.rejects(f.s.seller(A,'activate',{}),/CONNECTION_NOT_ACTIVE/);
  await f.op('activate',{ownerId:A});
  assert.equal((await f.s.bindingFor('101','111'))?.ownerId,A);
  assert.equal(await f.s.bindingFor('202','111'),null);
  await assert.rejects(f.s.seller(B,'draft',{kind:'OFFER'}),/CONNECTION_NOT_ACTIVE/);
});
test('registered lines cannot query another shop or execute private payment commands; duplicate inbound has one reply',async()=>{
  const f=fixture();await f.connect();await f.connect(B);await f.op('switch',{enabled:true});
  const m=f.msg('PRODUCT dress');await Promise.allSettled([f.s.inbound(m),f.s.inbound(m)]);await f.s.inbound(m);
  assert.equal(f.sent.length,1);assert.match(f.sent[0].body.text,/Blue dress/);assert.equal(f.sent[0].phoneId,'111');
  await f.inbound('SHOP other-shop phone');assert.doesNotMatch(f.sent.at(-1).body.text,/Red phone/);
  await f.inbound('STATUS BBBB-2222');assert.doesNotMatch(f.sent.at(-1).body.text,/900,000|Deal BBBB/);
  await f.inbound('PRODUCT phone',{accountId:'202',phoneId:'222'});assert.match(f.sent.at(-1).body.text,/Red phone/);assert.equal(f.sent.at(-1).phoneId,'222');
});
test('only consented contacts in exact vendor can receive operator-approved offers; receipt proof and duplicate sweep',async()=>{
  const f=fixture();await f.connect();await f.connect(B);await f.op('switch',{enabled:true});
  await f.inbound('hello',{address:'+2348044444444'});
  await f.inbound('START OFFERS',{accountId:'202',phoneId:'222',address:'+2348055555555'});
  const c=await f.draft();await assert.rejects(f.op('approve',{ownerId:A,id:c.id}),/NO_CONSENTED/);
  await f.inbound('START OFFERS');
  const result:any=await f.op('approve',{ownerId:A,id:c.id});assert.equal(result.recipientCount,1);
  await assert.rejects(f.op('approve',{ownerId:A,id:c.id}),/CAMPAIGN_NOT_PENDING/);
  f.clock(130000);await Promise.allSettled([f.s.sweep(),f.s.sweep()]);await f.s.sweep();
  assert.equal(f.templates().length,1);const t=f.templates()[0];assert.equal(t.to,BUYER);assert.equal(t.phoneId,'111');
  await f.s.receipt('202',{id:t.cb,providerId:'wamid.5',phoneId:'111',address:BUYER,status:'DELIVERED',at:new Date(START).toISOString()});
  let m:any=await f.s.seller(A,'campaignMetrics',{id:c.id});assert.equal(m.counts.ACCEPTED,1);
  await f.s.receipt('101',{id:t.cb,providerId:'wamid.'+f.sent.length,phoneId:'111',address:BUYER,status:'DELIVERED',at:new Date(START).toISOString()});
  m=await f.s.seller(A,'campaignMetrics',{id:c.id});assert.equal(m.counts.DELIVERED,1);
  await assert.rejects(f.s.seller(B,'campaignMetrics',{id:c.id}),/CAMPAIGN_NOT_FOUND/);
});
test('STOP after approval blocks send, even while paused and with out-of-order consent event',async()=>{
  const f=fixture();await f.connect();await f.op('switch',{enabled:true});
  await f.inbound('START OFFERS');const c=await f.draft();await f.op('approve',{ownerId:A,id:c.id});
  f.clock(1000);await f.inbound('hello');await f.s.seller(A,'pause');
  await f.inbound('STOP',{at:new Date(START).toISOString()});await f.op('activate',{ownerId:A});
  await f.inbound('START OFFERS',{at:new Date(START).toISOString()});
  f.clock(130000);await f.s.sweep();assert.equal(f.templates().length,0);
  const m:any=await f.s.seller(A,'campaignMetrics',{id:c.id});assert.equal(m.counts.SKIPPED,1);
});
test('scheduled campaign cancelled or emergency switch disabled never sends',async()=>{
  const f=fixture();await f.connect();await f.op('switch',{enabled:true});await f.inbound('START OFFERS');
  const a=await f.draft();await f.op('approve',{ownerId:A,id:a.id});await f.s.seller(A,'cancel',{id:a.id});
  const b=await f.draft();await f.op('approve',{ownerId:A,id:b.id});await f.op('switch',{enabled:false});
  f.clock(130000);await f.s.sweep();assert.equal(f.templates().length,0);
  await f.op('switch',{enabled:true});await f.s.sweep();assert.equal(f.templates().length,1);
});
test('buyer reminder requires verified phone and exact seller deal, and payment before delivery prevents send',async()=>{
  const f=fixture();await f.connect();await f.op('switch',{enabled:true});
  await f.inbound('REMIND ME AAAA-1111',{address:'+2348044444444'});
  const c=await f.draft('REMINDER');await assert.rejects(f.op('approve',{ownerId:A,id:c.id}),/NO_CONSENTED/);
  await f.inbound('REMIND ME AAAA-1111');await f.op('approve',{ownerId:A,id:c.id});
  f.deals[0].status='FUNDED';f.clock(130000);await f.s.sweep();assert.equal(f.templates().length,0);
});
test('reminder consent consumed once and ambiguous provider send never retried',async()=>{
  const f=fixture();await f.connect();await f.op('switch',{enabled:true});await f.inbound('REMIND ME AAAA-1111');
  const a=await f.draft('REMINDER'),b=await f.draft('REMINDER');await f.op('approve',{ownerId:A,id:a.id});await f.op('approve',{ownerId:A,id:b.id});
  f.fail();f.clock(130000);await f.s.sweep();await f.s.sweep();assert.equal(f.templates().length,1);
  const reports:any[]=[await f.s.seller(A,'campaignMetrics',{id:a.id}),await f.s.seller(A,'campaignMetrics',{id:b.id})];
  assert.equal(reports.reduce((n,m)=>n+(m.counts.UNKNOWN??0),0),1);
});
test('template and product eligibility rechecked at send, quiet hours refuse scheduling',async()=>{
  const f=fixture();await f.connect();await f.op('switch',{enabled:true});await f.inbound('START OFFERS');
  await assert.rejects(f.draft('OFFER',A,Date.parse('2026-12-16T02:00:00Z')),/QUIET_HOURS/);
  await assert.rejects(f.s.seller(A,'draft',{kind:'OFFER',listingId:'phone-b',dueAt:new Date(START+120000).toISOString()}),/ITEM_UNAVAILABLE/);
  const a=await f.draft();await f.op('approve',{ownerId:A,id:a.id});f.noTemplate();f.clock(130000);await f.s.sweep();assert.equal(f.templates().length,0);
});
test('report uses only seller cohort, labels gross face value and suppresses sparse forecast',async()=>{
  const f=fixture();const r:any=await f.s.seller(A,'report');
  assert.equal(r.periods.reduce((n:number,x:any)=>n+x.deals,0),1);assert.equal(r.periods.reduce((n:number,x:any)=>n+x.releasedDealValue,0),0);assert.equal(r.forecastNext7DaysFundedDeals,null);assert.match(r.valueDefinition,/not seller revenue/);
});
test('Graph checks exact approved category/body and fixed Meta host, no arbitrary URL',async()=>{
  const requests:any[]=[];
  const request=async(u:any,opts:any)=>{requests.push({url:String(u),opts});return new Response(JSON.stringify({data:[{name:'cleer_vendor_offer_v1',language:'en_US',status:'APPROVED',category:'MARKETING',components:[{type:'BODY',text:OFFER}]}]}));};
  const m=new GraphMeta({VENDOR_AI_GRAPH_VERSION:'v27.0',VENDOR_AI_ACCESS_TOKEN:'testtoken'},request as any);
  await m.verifyTemplate('111','OFFER');assert.match(requests[0].url,/^https:\/\/graph.facebook.com\/v27.0\/111\/message_templates/);
  await assert.rejects(m.verifyTemplate('111','REMINDER'),/TEMPLATE_NOT_APPROVED/);
  await assert.rejects(m.verifyTemplate('https://bad.example','OFFER'),/META_NOT_READY/);
});
test('seller product or shop text changed after drafting or approval requires a new reviewed draft',async()=>{
  const f=fixture();await f.connect();await f.op('switch',{enabled:true});await f.inbound('START OFFERS');
  const c=await f.draft();f.items[0].title='Changed after drafting';await assert.rejects(f.op('approve',{ownerId:A,id:c.id}),/DRAFT_CHANGED/);
  const d=await f.draft();await f.op('approve',{ownerId:A,id:d.id});f.items[0].title='Changed after approval';
  f.clock(130000);await f.s.sweep();assert.equal(f.templates().length,0);
});
