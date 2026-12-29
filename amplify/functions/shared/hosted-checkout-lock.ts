import { createHash } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { CHECKOUT_EDIT_LOCK_MS, EXPIRED_CHECKOUT_ACTOR, HOSTED_COLLECTION_ID_PREFIX } from './checkout-attempt-policy';
import { HOSTED_PREFIX, createHostedLink, type HostedLinkRequest } from './flutterwave-v3';
import { moneyUpdate } from './payment-settlement';
const db=DynamoDBDocumentClient.from(new DynamoDBClient({}));
type Store={send:(command:any)=>Promise<any>};
const unavailable=()=>new Error('PAYMENT_CONFIRMATION_PENDING|We are checking your payment attempt. Do not pay again. Check your deal or contact Cleer support.');
const alreadyPaid=()=>new Error('ALREADY_PAID|This deal is already paid. Check your deal.');
const otherMethodStarted=()=>new Error('OTHER_PAYMENT_STARTED|You started a bank transfer or USSD payment for this deal in the last 6 hours. Finish paying that way, or come back later to pay by card.');
/** A deal can have this many card attempts. Each one replaces the one before. */
export const MAX_HOSTED_ATTEMPTS=10;
/** A claim with no payment record yet may be a request still running; after this it was abandoned. */
const CLAIM_IN_FLIGHT_MS=2*60_000;
/** Attempt 0 keeps the reference deals had before attempts were numbered, so their pages and locks still match. */
export const hostedReference=(agreementId:string,attempt:number)=>createHash('sha256').update('cleer-hosted-v2:'+agreementId+(attempt?':'+attempt:'')).digest('hex').slice(0,32);

/**
 * One live card page per deal. The claim is saved before Flutterwave is contacted, and an unknown provider outcome
 * stays pending: no second page while the first could still take money.
 *
 * A new page replaces the last one only when that one can no longer pay this deal:
 *  - it failed or was cancelled, or
 *  - it is more than 6 hours old (CHECKOUT_EDIT_LOCK_MS, the age at which a delivery change may also replace it).
 * A replaced attempt is marked superseded. A payment that still lands on it opens a staff case and is refunded,
 * never counted toward the deal (payment-settlement.ts settleFunding). A bank transfer or USSD payment started in the
 * last 6 hours holds card back the same way; an older one is superseded too.
 */
export async function lockedHostedCheckout(client:any,owner:string,request:Omit<HostedLinkRequest,'reference'>,gatewayFee:number,opts:{store?:Store;table?:string;now?:number;create?:typeof createHostedLink}={}){
  const {store=db,table=process.env.HOSTED_CHECKOUT_TABLE,now=Date.now(),create=createHostedLink}=opts;
  if(!table)throw unavailable();
  const ms=(at:unknown)=>typeof at==='number'?at:Date.parse(String(at??''));
  const young=(at:unknown)=>{const t=ms(at);return !Number.isFinite(t)||now-t<=CHECKOUT_EDIT_LOCK_MS;};
  /** Marks an attempt that can no longer pay this deal as superseded. A lost race means the provider answered first. */
  const supersede=async(tx:any)=>{
    if(tx.lastUpdatedBy===EXPIRED_CHECKOUT_ACTOR)return;
    await moneyUpdate(client,'Transaction',{id:tx.id,status:'CANCELLED',lastUpdatedBy:EXPIRED_CHECKOUT_ACTOR},{status:{eq:tx.status}}).catch(()=>{throw unavailable();});
  };
  const keys=(attempt:number)=>{
    const reference=hostedReference(request.agreementId,attempt);
    return {reference,id:HOSTED_COLLECTION_ID_PREFIX+reference,flutterwaveId:HOSTED_PREFIX+reference,key:{id:'HOSTEDLOCK#'+reference},cachedKey:{id:'HOSTEDLINK#'+reference}};
  };

  async function claim(attempt:number){
    const {reference,id,flutterwaveId,key,cachedKey}=keys(attempt);
    // Bank transfer and USSD attempts, and any from before the lock existed: card waits while one could still pay.
    const historical=await client.models.Transaction.transactionsByAgreement({agreementId:request.agreementId},{limit:100});
    if(historical.errors?.length||historical.nextToken||!Array.isArray(historical.data))throw unavailable();
    const mine=historical.data.filter((x:any)=>x.agreementId===request.agreementId);
    if(mine.some((x:any)=>x.status==='SUCCESSFUL'))throw alreadyPaid();
    const open=mine.filter((x:any)=>x.status==='PENDING'&&!String(x.id).startsWith(HOSTED_COLLECTION_ID_PREFIX));
    if(open.some((x:any)=>young(x.createdAt)))throw otherMethodStarted();
    for(const x of open)await supersede(x);
    // No link is created on ambiguous persistence, even if the conditional write actually succeeded.
    try{await store.send(new PutCommand({TableName:table,Item:{...key,owner,amount:request.amount,currency:request.currency,createdAt:now,state:'CLAIMED',attempt},ConditionExpression:'attribute_not_exists(id)'}));}
    catch{throw unavailable();}
    try{
      const tx=await client.models.Transaction.create({id,agreementId:request.agreementId,reference,flutterwaveId,amount:request.amount,currency:request.currency,cleerFee:0,gatewayFee,paymentMethodType:'CARD',status:'PENDING',owner,lastUpdatedBy:owner});
      if(tx.errors?.length||!tx.data)throw unavailable();
      const link=await create({...request,reference});
      const url=new URL(link);
      if(url.protocol!=='https:'||url.username||url.password||url.port||!(url.hostname==='flutterwave.com'||url.hostname.endsWith('.flutterwave.com')))throw unavailable();
      await store.send(new PutCommand({TableName:table,Item:{...cachedKey,link,expiresAt:Math.floor(now/1000)+21600},ConditionExpression:'attribute_not_exists(id)'}));
      await store.send(new UpdateCommand({TableName:table,Key:key,UpdateExpression:'SET #state = :ready',ConditionExpression:'#state = :claimed',ExpressionAttributeNames:{'#state':'state'},ExpressionAttributeValues:{':ready':'READY',':claimed':'CLAIMED'}}));
      return {id:flutterwaveId,reference,link,amount:request.amount};
    }catch{console.warn('HOSTED_CHECKOUT_UNCONFIRMED');throw unavailable();}
  }

  for(let attempt=0;attempt<MAX_HOSTED_ATTEMPTS;attempt++){
    const {reference,id,flutterwaveId,key,cachedKey}=keys(attempt);
    const row=(await store.send(new GetCommand({TableName:table,Key:key,ConsistentRead:true}))).Item;
    if(!row)return claim(attempt);
    const tx=await client.models.Transaction.get({id});
    if(tx.errors?.length)throw unavailable();
    const t=tx.data;
    if(t?.status==='SUCCESSFUL')throw alreadyPaid();
    // The page already given out, still good: the same one again.
    if(t?.status==='PENDING'&&row.state==='READY'&&young(row.createdAt)&&row.owner===owner&&row.amount===request.amount&&row.currency===request.currency
      &&t.owner===owner&&t.agreementId===request.agreementId){
      const cached=(await store.send(new GetCommand({TableName:table,Key:cachedKey,ConsistentRead:true}))).Item;
      if(cached&&typeof cached.link==='string'&&cached.expiresAt>Math.floor(now/1000))return {id:flutterwaveId,reference,link:cached.link,amount:request.amount};
    }
    if(!t){
      // The record is written before the page, so none means no page exists, unless that request is still running.
      if(!Number.isFinite(ms(row.createdAt))||now-ms(row.createdAt)<CLAIM_IN_FLIGHT_MS)throw unavailable();
      continue;
    }
    if(t.agreementId!==request.agreementId)throw unavailable();
    if(t.status==='FAILED'||t.status==='CANCELLED'){await supersede(t);continue;}
    if(t.status==='PENDING'&&!young(row.createdAt)){await supersede(t);continue;}
    // A page from the last 6 hours that could still take money (another person, another amount, or not confirmed).
    throw unavailable();
  }
  throw unavailable();
}
