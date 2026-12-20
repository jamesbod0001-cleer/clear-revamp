import { createHash } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { HOSTED_COLLECTION_ID_PREFIX } from './checkout-attempt-policy';
import { HOSTED_PREFIX, createHostedLink, type HostedLinkRequest } from './flutterwave-v3';
const db=DynamoDBDocumentClient.from(new DynamoDBClient({}));
type Store={send:(command:any)=>Promise<any>};
const unavailable=()=>new Error('PAYMENT_CONFIRMATION_PENDING|We are checking your payment attempt. Do not pay again. Check your deal or contact Cleer support.');
/** Single hosted provider attempt per deal. Persist the claim before contacting Flutterwave.
 * Unknown provider outcome stays pending for reconciliation; never issue another link automatically. */
export async function lockedHostedCheckout(client:any,owner:string,request:Omit<HostedLinkRequest,'reference'>,gatewayFee:number,opts:{store?:Store;table?:string;now?:number;create?:typeof createHostedLink}={}){
  const {store=db,table=process.env.HOSTED_CHECKOUT_TABLE,now=Date.now(),create=createHostedLink}=opts;
  if(!table)throw unavailable();
  const reference=createHash('sha256').update('cleer-hosted-v2:'+request.agreementId).digest('hex').slice(0,32);
  const id=HOSTED_COLLECTION_ID_PREFIX+reference,flutterwaveId=HOSTED_PREFIX+reference;
  const key={id:'HOSTEDLOCK#'+reference}, cachedKey={id:'HOSTEDLINK#'+reference};
  const current=async()=>(await store.send(new GetCommand({TableName:table,Key:key,ConsistentRead:true}))).Item;
  const reuse=async(row:any)=>{
    if(!row||row.owner!==owner||row.amount!==request.amount||row.currency!==request.currency||row.state!=='READY'||now-row.createdAt>6*3600000)throw unavailable();
    const tx=await client.models.Transaction.get({id});
    if(tx.errors?.length||tx.data?.status!=='PENDING'||tx.data?.owner!==owner||tx.data?.agreementId!==request.agreementId)throw unavailable();
    const cached=(await store.send(new GetCommand({TableName:table,Key:cachedKey,ConsistentRead:true}))).Item;
    if(!cached||typeof cached.link!=='string'||cached.expiresAt<=Math.floor(now/1000))throw unavailable();
    return {id:flutterwaveId,reference,link:cached.link,amount:request.amount};
  };
  const old=await current();
  if(old)return reuse(old);
  // Pre-upgrade attempts are not represented in this new lock; do not open a card page alongside an unresolved collection.
  const historical=await client.models.Transaction.transactionsByAgreement({agreementId:request.agreementId},{limit:100});
  if(historical.errors?.length||historical.nextToken||!Array.isArray(historical.data)||historical.data.some((t:any)=>t.agreementId===request.agreementId&&['PENDING','SUCCESSFUL'].includes(t.status)))throw unavailable();
  // No link is created on ambiguous persistence, even if the conditional write actually succeeded.
  try{await store.send(new PutCommand({TableName:table,Item:{...key,owner,amount:request.amount,currency:request.currency,createdAt:now,state:'CLAIMED'},ConditionExpression:'attribute_not_exists(id)'}));}
  catch{const raced=await current();if(raced)return reuse(raced);throw unavailable();}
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
