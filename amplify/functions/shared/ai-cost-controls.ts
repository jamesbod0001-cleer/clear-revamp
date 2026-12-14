import { randomUUID } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}), { marshallOptions:{removeUndefinedValues:true} });
const SMALL = 'eu.anthropic.claude-haiku-4-5-20251001-v1:0';
const LARGE = 'eu.anthropic.claude-sonnet-4-6';
export function chooseAiModel(kind:string,prompt='') {
 const sensitive=/refund|disput|fraud|payout|stolen|chargeback|identity|kyc|suspend|release.*fund|money.*miss/i.test(prompt);
 return ['RISK','OPERATIONS','DISPUTE'].includes(kind)||sensitive
  ? process.env.AI_COMPLEX_MODEL_ID||process.env.SUPPORT_LLM_MODEL_ID||process.env.ADMIN_COPILOT_MODEL_ID||LARGE
  : process.env.AI_SIMPLE_MODEL_ID||SMALL;
}
/** Conservative micro-USD/token policy rates (2x baseline list rates). Unknown models fail closed. */
export function modelRates(model:string) {
 if(model.includes('claude-haiku-4-5'))return{input:2,output:10};
 if(model.includes('claude-sonnet-4-6'))return{input:6,output:30};
 throw new Error('AI_MODEL_UNPRICED');
}
/**
 * The day's AI money is shared out so one busy feature can't switch off another (owner, 14 Dec 2026): support and
 * disputes get half, search three tenths, listing help two tenths. Each call must fit both its own share and the
 * day's total. A kind not named here counts as support, the most protected share.
 */
export const AI_POOL_SHARES={SUPPORT:0.5,SEARCH:0.3,LISTING:0.2} as const;
export type AiPool=keyof typeof AI_POOL_SHARES;
export const aiPoolOf=(kind:string):AiPool=>kind==='NEARBY'?'SEARCH':kind==='LISTING'||kind==='LISTING_IMAGE'?'LISTING':'SUPPORT';
/**
 * A picture costs tokens by its size, not its bytes: at most about 1,600 for the largest a model reads. Reserved
 * above that, and settled to what the model reports. Only the import of products from pictures (LISTING_IMAGE) may
 * send one, one picture a call, of at most IMAGE_MAX_BASE64 characters.
 */
export const IMAGE_RESERVE_TOKENS=2000,IMAGE_MAX_BASE64=2_000_000;
export async function meteredInference(request:any,invoke:(request:any)=>Promise<any>,kind:string,store:any=db,table=process.env.AI_BUDGET_TABLE,now=new Date()) {
 if(!table) {
  if(process.env.AWS_LAMBDA_FUNCTION_NAME)throw new Error('AI_BUDGET_UNAVAILABLE');
  // Local injected model adapters are used by existing offline tests only.
  return invoke(request);
 }
 const daily=Number(process.env.AI_DAILY_BUDGET_USD??5);
 if(!Number.isFinite(daily)||daily<=0||daily>1000)throw new Error('AI_BUDGET_UNAVAILABLE');
 // A picture's data is left out of the byte count (it is priced by IMAGE_RESERVE_TOKENS) and bounded on its own.
 let pictures=0,pictureChars=0;
 const text=JSON.stringify(request,(_key,value)=>value&&typeof value==='object'&&value.type==='image'
  ?(pictures++,pictureChars=Math.max(pictureChars,String(value.source?.data??'').length),{type:'image'}):value);
 const rates=modelRates(request.model),bytes=Buffer.byteLength(text,'utf8');
 if(bytes>200000||!Number.isInteger(request.max_tokens)||request.max_tokens<1||request.max_tokens>2000)throw new Error('AI_INPUT_LIMIT');
 // UTF-8 byte count plus overhead safely bounds text tokens. Documents are never sent; a picture only by LISTING_IMAGE.
 if(/"type"\s*:\s*"document"/.test(text))throw new Error('AI_INPUT_LIMIT');
 if(pictures>0&&(kind!=='LISTING_IMAGE'||pictures>1||pictureChars<1||pictureChars>IMAGE_MAX_BASE64))throw new Error('AI_INPUT_LIMIT');
 const reserve=Math.ceil((bytes+4096+pictures*IMAGE_RESERVE_TOKENS)*rates.input+request.max_tokens*rates.output),limit=Math.floor(daily*1000000);
 const pool=aiPoolOf(kind),poolLimit=Math.floor(limit*AI_POOL_SHARES[pool]);
 if(reserve>poolLimit)throw new Error('AI_GLOBAL_LIMIT|Ava’s daily allowance is used. Please contact support or try tomorrow.');
 const day=now.toISOString().slice(0,10),budgetId='DAY#'+day,poolId=budgetId+'#'+pool,id='CALL#'+randomUUID(),expiresAt=Math.floor(now.getTime()/1000)+90*86400;
 try {
  await store.send(new TransactWriteCommand({TransactItems:[
   {Update:{TableName:table,Key:{id:budgetId},UpdateExpression:'SET expiresAt = :ttl, ceilingMicroUsd = :limit ADD reservedMicroUsd :amount, calls :one',ConditionExpression:'attribute_not_exists(reservedMicroUsd) OR reservedMicroUsd <= :available',ExpressionAttributeValues:{':ttl':expiresAt,':limit':limit,':amount':reserve,':available':limit-reserve,':one':1}}},
   {Update:{TableName:table,Key:{id:poolId},UpdateExpression:'SET expiresAt = :ttl, ceilingMicroUsd = :limit ADD reservedMicroUsd :amount, calls :one',ConditionExpression:'attribute_not_exists(reservedMicroUsd) OR reservedMicroUsd <= :available',ExpressionAttributeValues:{':ttl':expiresAt,':limit':poolLimit,':amount':reserve,':available':poolLimit-reserve,':one':1}}},
   {Put:{TableName:table,Item:{id,budgetId,kind,pool,model:request.model,reservedMicroUsd:reserve,status:'RESERVED',createdAt:now.toISOString(),expiresAt},ConditionExpression:'attribute_not_exists(id)'}},
  ]}));
 }catch(e:any){if(e.name==='TransactionCanceledException')throw new Error('AI_GLOBAL_LIMIT|Ava’s daily allowance is used. Please contact support or try tomorrow.');throw new Error('AI_BUDGET_UNAVAILABLE');}
 let response:any;
 try {response=await invoke(request);}catch(error){
  // An ambiguous timeout may still have incurred cost. Keep its reservation; never retry automatically.
  console.warn('AI_INFERENCE_UNCONFIRMED',{callId:id,model:request.model});throw error;
 }
 const usage=response.usage,input=usage?.input_tokens,output=usage?.output_tokens;
 const valid=Number.isInteger(input)&&input>=0&&Number.isInteger(output)&&output>=0;
 // Cache tokens are included conservatively if a future caller adds caching.
 const cache=Number(usage?.cache_creation_input_tokens??0)+Number(usage?.cache_read_input_tokens??0);
 const charged=valid&&Number.isFinite(cache)&&cache>=0?Math.ceil((input+cache*2)*rates.input+output*rates.output):reserve;
 const delta=charged-reserve;
 try {
  await store.send(new TransactWriteCommand({TransactItems:[
   {Update:{TableName:table,Key:{id:budgetId},UpdateExpression:'ADD reservedMicroUsd :delta, inputTokens :input, outputTokens :output',ExpressionAttributeValues:{':delta':delta,':input':valid?input:0,':output':valid?output:0}}},
   {Update:{TableName:table,Key:{id:poolId},UpdateExpression:'ADD reservedMicroUsd :delta, inputTokens :input, outputTokens :output',ExpressionAttributeValues:{':delta':delta,':input':valid?input:0,':output':valid?output:0}}},
   {Update:{TableName:table,Key:{id},UpdateExpression:'SET #status = :status, inputTokens = :input, outputTokens = :output, estimatedMicroUsd = :cost',ConditionExpression:'#status = :reserved',ExpressionAttributeNames:{'#status':'status'},ExpressionAttributeValues:{':status':valid?'METERED':'MISSING_USAGE',':reserved':'RESERVED',':input':valid?input:0,':output':valid?output:0,':cost':charged}}},
  ]}));
 }catch { console.error('AI_USAGE_SETTLEMENT_FAILED',{callId:id,model:request.model,inputTokens:valid?input:null,outputTokens:valid?output:null}); }
 if(charged>reserve)console.error('AI_RESERVATION_EXCEEDED',{callId:id});
 console.info('AI_TOKEN_USAGE',{model:request.model,kind,inputTokens:valid?input:null,outputTokens:valid?output:null,estimatedMicroUsd:charged});
 return response;
}
