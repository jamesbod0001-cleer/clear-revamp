import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand, QueryCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import { gatewayFeeFor } from './rules';
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}), { marshallOptions: { removeUndefinedValues: true } });
export const OVERVIEW_KINDS = ['Agreement', 'Transaction', 'User', 'Dispute', 'IdentityVerification', 'ExceptionCase'];
type Metrics = Record<string, number>;
export type OverviewTables = { projection: string; aggregate: string };
const configured = (): OverviewTables => ({ projection: process.env.OVERVIEW_PROJECTION_TABLE!, aggregate: process.env.OVERVIEW_AGGREGATE_TABLE! });
const lagosDay = (value: string | number) => new Date(new Date(value).getTime() + 3600000).toISOString().slice(0, 10);
const cents = (v: unknown) => Math.round(Number(v ?? 0) * 100);
const funded = ['FUNDED','IN_PROGRESS','READY_FOR_RELEASE','DISPUTED','PROCESSING_RELEASE','RELEASED'];
export function overviewMetrics(kind: string, row: any, reached: string[] = []): Metrics {
 const m: Metrics = {}; if (!row || row.deleted) return m;
 if (kind === 'Agreement') {
  m['agreements']=1; m['agreementValue']=cents(row.amount);
  m[`status:${row.status}:count`]=1; m[`status:${row.status}:value`]=cents(row.amount);
  m[`category:${row.category ?? 'OTHER'}:count`]=1; m[`category:${row.category ?? 'OTHER'}:value`]=cents(row.amount);
  const seen = new Set([...reached, row.status]);
  m['funnel:created']=1;
  m['funnel:accepted']=Number(!!row.acceptedAt || funded.some(s=>seen.has(s)));
  m['funnel:funded']=Number(!!row.fundedAt || funded.some(s=>seen.has(s)));
  m['funnel:ready']=Number(['READY_FOR_RELEASE','PROCESSING_RELEASE','RELEASED'].some(s=>seen.has(s)));
  m['funnel:released']=Number(seen.has('RELEASED'));
  // Admin-Overview "Open transactions": the buyer must act next (pay, or accept a deal the seller started).
  if (row.status==='AWAITING_FUNDING' || (row.status==='AWAITING_RECIPIENT' && row.initiatorRole==='RECIPIENT')) m['waitingBuyer']=1;
  // "Avg. time to release": funded → released, for released deals that carry both times.
  const releaseMs = row.status==='RELEASED' && row.fundedAt && row.releasedAt ? Date.parse(row.releasedAt)-Date.parse(row.fundedAt) : NaN;
  if (Number.isFinite(releaseMs) && releaseMs>=0) {m['releaseTimed']=1;m['releaseMinutes']=Math.round(releaseMs/60000);}
  // Free first deals: the Cleer fee not charged on a paid deal that carried the waiver.
  if (row.feeWaived===true && funded.includes(row.status)) m['feesWaived']=cents(gatewayFeeFor(Number(row.amount ?? 0)));
 } else if (kind === 'Transaction' && row.status === 'SUCCESSFUL' && (row.type ?? 'CHARGE') === 'CHARGE') {
  m['payments']=1;m['paidVolume']=cents(row.amount);m['cleerRevenue']=cents(row.cleerFee);m['gatewayFees']=cents(row.gatewayFee);
  m[`method:${row.paymentMethodType ?? 'UNKNOWN'}:count`]=1;m[`method:${row.paymentMethodType ?? 'UNKNOWN'}:value`]=cents(row.amount);
 } else if (kind === 'User') m['users']=1;
 else if (kind === 'Dispute') m['openDisputes']=Number(!['RESOLVED','DISMISSED'].includes(row.status));
 else if (kind === 'IdentityVerification') m['kycQueue']=Number(row.status==='MANUAL_REVIEW');
 else if (kind === 'ExceptionCase') {m['openExceptions']=Number(row.status==='OPEN');m['highExceptions']=Number(row.status==='OPEN' && row.severity==='HIGH');}
 return m;
}
const merge = (...maps: Metrics[]): Metrics => {const out: Metrics={};for(const m of maps)for(const [k,v] of Object.entries(m))out[k]=(out[k]??0)+v;return out;};
const negate = (m: Metrics) => Object.fromEntries(Object.entries(m).map(([k,v])=>[k,-v]));
const shard = (id: string) => [...id].reduce((n,c)=>(n*31+c.charCodeAt(0))>>>0,0)%8;
/** Per-entity sequence + optimistic aggregate revisions make stream retries/concurrency idempotent. */
export async function projectOverview(kind: string, row: any, previous: any = {}, sequence?: string, source = '', store: any = db, tables = configured(), historical: string[] = [], recompute = false) {
 if (!OVERVIEW_KINDS.includes(kind)) return;
 if (!tables.projection || !tables.aggregate) { if(process.env.AWS_LAMBDA_FUNCTION_NAME)throw new Error('OVERVIEW_NOT_CONFIGURED'); return; }
 const entityId=row?.id??previous?.id;if(!entityId)throw new Error('OVERVIEW_MISSING_ID');
 const id=`ENTITY#${kind}#${entityId}`, n=shard(id);
 for(let attempt=0;attempt<12;attempt++) {
  const old=(await store.send(new GetCommand({TableName:tables.projection,Key:{id},ConsistentRead:true}))).Item;
  // recompute (backfill of new metrics): metrics are rebuilt from the scanned row; a deleted entity stays deleted.
  if(recompute && old?.deleted) return;
  if(!recompute && !sequence && old && (!historical.length || old.deleted || historical.every(s=>(old.reached??[]).includes(s)))) return;
  if(sequence && old?.source===source && old.sequence && BigInt(old.sequence)>=BigInt(sequence))return;
  const reached=kind==='Agreement'?[...new Set([...(old?.reached??[]),...historical,previous?.status,row?.status].filter(Boolean))]:[];
  const historicalOnly=!sequence && !!old && !recompute;
  const deleted=historicalOnly?old.deleted:!row?.id;
  const metrics=historicalOnly?{...old.metrics}:overviewMetrics(kind,deleted?null:row,reached);
  if(historicalOnly && kind==='Agreement') {
   for(const [stage,states] of Object.entries({accepted:funded,funded,ready:['READY_FOR_RELEASE','PROCESSING_RELEASE','RELEASED'],released:['RELEASED']}))
    if(states.some(s=>reached.includes(s)))metrics['funnel:'+stage]=1;
  }
  const day=historicalOnly?old.day:!deleted && row.createdAt && Number.isFinite(Date.parse(row.createdAt))?lagosDay(row.createdAt):null;
  const changes=new Map<string,Metrics>();
  const change=(scope:string,bucket:string,m:Metrics)=>{const k=scope+'|'+bucket;changes.set(k,merge(changes.get(k)??{},m));};
  change('TOTAL',String(n),merge(negate(old?.metrics??{}),metrics));
  if(old?.day)change('DAY',old.day+'#'+n,negate(old.metrics));
  if(day)change('DAY',day+'#'+n,metrics);
  const transactions:any[]=[{Put:{TableName:tables.projection,Item:{id,revision:(old?.revision??0)+1,sequence:historicalOnly||(recompute&&old)?old.sequence:sequence,source:historicalOnly||(recompute&&old)?old.source:source,reached,day,metrics,deleted},ConditionExpression:old?'revision = :r':'attribute_not_exists(id)',...(old?{ExpressionAttributeValues:{':r':old.revision}}:{})}}];
  for(const [key,delta] of changes) {
   if(!Object.values(delta).some(v=>v!==0))continue;
   const [scope,bucket]=key.split('|');const current=(await store.send(new GetCommand({TableName:tables.aggregate,Key:{scope,bucket},ConsistentRead:true}))).Item;
   transactions.push({Put:{TableName:tables.aggregate,Item:{scope,bucket,revision:(current?.revision??0)+1,metrics:merge(current?.metrics??{},delta),updatedAt:new Date().toISOString()},ConditionExpression:current?'revision = :r':'attribute_not_exists(#scope)',ExpressionAttributeNames:current?undefined:{'#scope':'scope'},...(current?{ExpressionAttributeValues:{':r':current.revision}}:{})}});
  }
  transactions.push({Update:{TableName:tables.projection,Key:{id:'META'},UpdateExpression:'ADD #version :one',ExpressionAttributeNames:{'#version':'version'},ExpressionAttributeValues:{':one':1}}});
  try {await store.send(new TransactWriteCommand({TransactItems:transactions}));return;}
  catch(e:any){if(!['TransactionCanceledException','ConditionalCheckFailedException','TransactionConflictException'].includes(e.name))throw e;}
 }
 throw new Error('OVERVIEW_PROJECTION_BUSY'); // stream retry keeps the update recoverable
}
async function queryRows(store:any,table:string,scope:string,from?:string) {
 const rows:any[]=[];let key:any;
 do {const r=await store.send(new QueryCommand({TableName:table,KeyConditionExpression:'#scope = :scope'+(from?' AND #bucket >= :from':''),ExpressionAttributeNames:{'#scope':'scope',...(from?{'#bucket':'bucket'}:{})},ExpressionAttributeValues:{':scope':scope,...(from?{':from':from}:{})},ExclusiveStartKey:key,ConsistentRead:true}));rows.push(...r.Items??[]);key=r.LastEvaluatedKey;}while(key);
 return rows;
}
const open = ['AWAITING_RECIPIENT','AWAITING_FUNDING',...funded.filter(s=>s!=='RELEASED')];
/** The KPI figures for one set of summed metrics (a period, the period before it, or all time). */
function kpis(v:Metrics) {
 return {agreementValue:(v.agreementValue??0)/100,agreementCount:v.agreements??0,paymentCount:v.payments??0,paidVolume:(v.paidVolume??0)/100,
  cleerRevenue:(v.cleerRevenue??0)/100,gatewayFees:(v.gatewayFees??0)/100,feesWaived:(v.feesWaived??0)/100,newUsers:v.users??0,
  releasedCount:v.releaseTimed??0,avgReleaseHours:v.releaseTimed?Math.round((v.releaseMinutes??0)/v.releaseTimed/6)/10:null};
}
/** First millisecond of the period: the Lagos day `days - 1` days before today (90 days for all time's trend). */
export function periodStart(days:number,now=new Date()) {
 const today=Date.parse(lagosDay(now.getTime())+'T00:00:00+01:00');return today-((days||90)-1)*86400000;
}
export function summarizeOverview(totals:Metrics,daily:any[],days:number,now=new Date()) {
 const trendDays=days||90,start=periodStart(days,now);
 const fromDay=lagosDay(start);const inDays=(from:string,to:string)=>daily.filter(r=>r.bucket.slice(0,10)>=from && r.bucket.slice(0,10)<=to);
 const selected=inDays(fromDay,lagosDay(now.getTime()));
 const values=days?merge(...selected.map(r=>r.metrics)):totals;
 // "% vs prev.": the same number of days just before the period. All time has nothing before it.
 const previous=days?kpis(merge(...inDays(lagosDay(start-days*86400000),lagosDay(start-86400000)).map(r=>r.metrics))):null;
 const counts=Object.fromEntries(funded.map(s=>[s,{n:totals[`status:${s}:count`]??0,value:(totals[`status:${s}:value`]??0)/100}]));
 const groups=(prefix:string)=>{const out:any={};for(const k of Object.keys(values)){if(!k.startsWith(prefix+':')||!k.endsWith(':count'))continue;const name=k.slice(prefix.length+1,-6);out[name]={count:values[k],value:(values[`${prefix}:${name}:value`]??0)/100};}return out;};
 const held=(m:Metrics)=>funded.filter(s=>s!=='RELEASED').reduce((n,s)=>n+(m[`status:${s}:value`]??0),0)/100;
 const trend=Array.from({length:trendDays},(_,i)=>{const day=lagosDay(start+i*86400000);const m=merge(...selected.filter(r=>r.bucket.startsWith(day+'#')).map(r=>r.metrics));return{day,value:(m.agreementValue??0)/100,count:m.agreements??0,paid:(m.paidVolume??0)/100,revenue:(m.cleerRevenue??0)/100,users:m.users??0,
  // Of the deals made that day: how much has been released to sellers, and how much is still held.
  released:(m['status:RELEASED:value']??0)/100,held:held(m)};});
 return {counts,inEscrow:funded.filter(s=>s!=='RELEASED').reduce((n,s)=>n+counts[s].value,0),openDisputes:totals.openDisputes??0,kycQueue:totals.kycQueue??0,openExceptions:totals.openExceptions??0,highExceptions:totals.highExceptions??0,
  openTransactions:open.reduce((n,s)=>n+(totals[`status:${s}:count`]??0),0),waitingOnBuyer:totals.waitingBuyer??0,
  analytics:{days,trendDays,from:days?new Date(start).toISOString():null,to:now.toISOString(),daily:trend,categories:groups('category'),paymentMethods:groups('method'),funnel:['created','accepted','funded','ready','released'].map(stage=>({stage,count:values['funnel:'+stage]??0})),...kpis(values),previous},asOf:now.toISOString()};
}
export async function readOverview(days:number,store:any=db,tables=configured(),now=new Date()) {
 if(![0,1,7,30,90].includes(days))throw new Error('INVALID_PERIOD');
 const meta=(await store.send(new GetCommand({TableName:tables.projection,Key:{id:'META'},ConsistentRead:true}))).Item;
 if(!meta?.ready)throw new Error('OVERVIEW_INITIALIZING|Dashboard totals are being prepared. Please try again shortly.');
 const id='CACHE#'+days;const cached=(await store.send(new GetCommand({TableName:tables.projection,Key:{id}}))).Item;
 if(cached?.expiresAtMs>now.getTime() && cached.version === meta.version)return cached.response;
 const [all,daily]=await Promise.all([queryRows(store,tables.aggregate,'TOTAL'),queryRows(store,tables.aggregate,'DAY',lagosDay(now.getTime()-181*86400000))]);
 const after=(await store.send(new GetCommand({TableName:tables.projection,Key:{id:'META'},ConsistentRead:true}))).Item;
 if(after?.version!==meta.version)throw new Error('OVERVIEW_UPDATING|Dashboard totals are updating. Please refresh shortly.');
 const response=summarizeOverview(merge(...all.map(r=>r.metrics)),daily,days,now);
 await store.send(new PutCommand({TableName:tables.projection,Item:{id,response,version:meta.version,expiresAtMs:now.getTime()+10000,expiresAt:Math.floor(now.getTime()/1000)+86400}}));return response;
}

/** Public, non-sensitive totals for the "Cleer in numbers" page. Counts only; no names, no single-deal values. */
export async function readPublicNumbers(store:any=db,aggregate=process.env.OVERVIEW_AGGREGATE_TABLE!,now=new Date()) {
 if(!aggregate)return null;
 const totals=merge(...(await queryRows(store,aggregate,'TOTAL')).map((r:any)=>r.metrics));
 const open=funded.filter(s=>s!=='RELEASED');
 // "This month" (Lagos): only what is counted on the day it happened — deals started, money paid in, people joined.
 // Completions are not split by month: a deal's day is the day it was made, not the day it finished.
 const monthStart=lagosDay(now.getTime()).slice(0,8)+'01';
 const month=merge(...(await queryRows(store,aggregate,'DAY',monthStart)).map((r:any)=>r.metrics));
 return {
  paidDeals:totals['funnel:funded']??0,
  month:{from:monthStart,dealsStarted:month.agreements??0,paidIn:(month.paidVolume??0)/100,newPeople:month.users??0,paidDeals:month['funnel:funded']??0},
  completedDeals:totals['status:RELEASED:count']??0,
  paidOut:(totals['status:RELEASED:value']??0)/100,
  openDeals:open.reduce((n,s)=>n+(totals[`status:${s}:count`]??0),0),
  heldNow:open.reduce((n,s)=>n+(totals[`status:${s}:value`]??0),0)/100,
  people:totals.users??0,
  openDisputes:totals.openDisputes??0,
 };
}

/**
 * Admin-Overview: open disputes where the other side's reply time (respondBy, 48 hours) has passed and they still
 * haven't answered. Time-based, so it is counted when the overview is read, not kept in the roll-up.
 */
export function repliesOverdue(disputes: { status?: string | null; stage?: string | null; respondBy?: string | null }[], now = new Date()): number {
  const t = now.getTime();
  return disputes.filter(d => (d.status === 'OPEN' || d.status === 'UNDER_REVIEW') && d.stage === 'AWAITING_RESPONSE'
    && !!d.respondBy && Number.isFinite(Date.parse(d.respondBy)) && Date.parse(d.respondBy) < t).length;
}
