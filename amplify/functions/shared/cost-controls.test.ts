import test from 'node:test';
import assert from 'node:assert/strict';
import { CostStore } from '../../test-support/cost-store';
import { projectOverview, readOverview } from './overview-rollup';
import { aiPoolOf, chooseAiModel, meteredInference } from './ai-cost-controls';
const tables={projection:'projection',aggregate:'aggregate'};
test('rollup replay, updates, removals and historical backfill preserve exact totals without scans',async()=>{
 const s=new CostStore();s.rows.set(s.key('projection',{id:'META'}),{id:'META',ready:true,version:0});
 const row={id:'a',status:'FUNDED',amount:12.34,createdAt:'2026-11-14T10:00:00Z'};
 await projectOverview('Agreement',row,{},'1','stream',s,tables);
 await projectOverview('Agreement',row,{},'1','stream',s,tables);
 assert.equal((await readOverview(0,s,tables)).inEscrow,12.34);
 await projectOverview('Agreement',{...row,status:'CANCELLED'},row,'2','stream',s,tables);
 assert.equal((await readOverview(0,s,tables)).inEscrow,0);
 await projectOverview('Agreement',row,{},undefined,'',s,tables,['RELEASED']);
 const r=await readOverview(0,s,tables);assert.equal(r.inEscrow,0);assert.equal(r.analytics.agreementCount,1);
 assert.equal(r.analytics.funnel.find((x:any)=>x.stage==='released')?.count,1);
 await projectOverview('Agreement',{},row,'3','stream',s,tables);
 assert.equal((await readOverview(0,s,tables)).analytics.agreementCount,0);
 assert.ok(!s.commands.some(c=>c.includes('Scan')));
});
test('AI daily reservations are atomic and ambiguous failures retain allowance',async()=>{
 const s=new CostStore(),request={model:chooseAiModel('SUPPORT','hello'),max_tokens:10,messages:[]};
 const old=process.env.AI_DAILY_BUDGET_USD;process.env.AI_DAILY_BUDGET_USD='0.02';
 try{
  await assert.rejects(meteredInference(request,async()=>{throw new Error('timeout');},'SUPPORT',s,'ai'),/timeout/);
  let invoked=0;await assert.rejects(meteredInference(request,async()=>{invoked++;return{};},'SUPPORT',s,'ai'),/AI_GLOBAL_LIMIT/);assert.equal(invoked,0);
 }finally{if(old===undefined)delete process.env.AI_DAILY_BUDGET_USD;else process.env.AI_DAILY_BUDGET_USD=old;}
});
test('AI tracks usage and routes sensitive requests to the complex model',async()=>{
 const s=new CostStore();await meteredInference({model:chooseAiModel('SUPPORT','hello'),max_tokens:10},async()=>({usage:{input_tokens:5,output_tokens:2}}),'SUPPORT',s,'ai');
 assert.equal([...s.rows.values()].find(r=>r.status==='METERED').estimatedMicroUsd,30);
 assert.match(chooseAiModel('SUPPORT','missing refund'),/sonnet/);
 await assert.rejects(meteredInference({model:'unknown',max_tokens:10},async()=>({}),'SUPPORT',s,'ai'),/UNPRICED/);
});
test('each AI feature has its own share of the day, so a busy search day cannot switch off support',async()=>{
 const s=new CostStore(),request={model:chooseAiModel('NEARBY','wig'),max_tokens:10,messages:[]};
 const old=process.env.AI_DAILY_BUDGET_USD;process.env.AI_DAILY_BUDGET_USD='0.06';
 const call=(kind:string)=>meteredInference(request,async()=>{throw new Error('timeout');},kind,s,'ai');
 try{
  // Each unconfirmed call keeps about 8,400 of the 60,000 day total: search has 18,000, listing 12,000, support 30,000.
  assert.equal(aiPoolOf('NEARBY'),'SEARCH');assert.equal(aiPoolOf('LISTING'),'LISTING');assert.equal(aiPoolOf('SOMETHING_NEW'),'SUPPORT');
  await assert.rejects(call('NEARBY'),/timeout/);await assert.rejects(call('NEARBY'),/timeout/);
  await assert.rejects(call('NEARBY'),/AI_GLOBAL_LIMIT/,'search has used its share');
  await assert.rejects(call('SUPPORT'),/timeout/,'support still answers');
  await assert.rejects(call('LISTING'),/timeout/);
  await assert.rejects(call('LISTING'),/AI_GLOBAL_LIMIT/,'listing has used its share');
  await assert.rejects(call('DISPUTE'),/timeout/);await assert.rejects(call('SUPPORT'),/timeout/);
  await assert.rejects(call('SUPPORT'),/AI_GLOBAL_LIMIT/,'support has used its share');
  const day=[...s.rows.values()].find(r=>/^DAY#\d{4}-\d\d-\d\d$/.test(r.id));
  assert.equal(day.calls,6);assert.ok(day.reservedMicroUsd<=60000,'the day total is never passed');
  assert.equal([...s.rows.values()].find(r=>/#SEARCH$/.test(r.id)).calls,2);
 }finally{if(old===undefined)delete process.env.AI_DAILY_BUDGET_USD;else process.env.AI_DAILY_BUDGET_USD=old;}
});
