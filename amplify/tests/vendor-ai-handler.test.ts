import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { DynamoDBDocumentClient, GetCommand, QueryCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
(globalThis as any).__fakeClient={models:{}};
const {handler}=await import('../functions/vendor-ai/handler');
const secret='vendor-secret-for-tests';
Object.assign(process.env,{VENDOR_AI_ENABLED:'true',VENDOR_AI_APP_SECRET:secret,VENDOR_AI_VERIFY_TOKEN:'verify-vendor-0123456789-0123456789',VENDOR_AI_TABLE:'vendor-fake'});
const http=(body:any,signature=true)=>{
  const raw=JSON.stringify(body);
  return {requestContext:{http:{method:'POST'}},body:raw,headers:{'x-hub-signature-256':signature?'sha256='+createHmac('sha256',secret).update(raw).digest('hex'):'invalid'}};
};
test('public URL cannot invoke operator or forged AppSync operations; invalid signature rejected',async()=>{
  assert.equal((await handler(http({mode:'vendor-ai-operator',action:'switch',payload:{enabled:true}},false)) as any).statusCode,401);
  assert.equal((await handler(http({mode:'vendor-ai-operator',action:'switch',payload:{enabled:true}})) as any).statusCode,200);
  assert.equal((await handler(http({info:{fieldName:'vendorAiAction'},identity:{sub:'seller-b'},arguments:{action:'status'}})) as any).statusCode,200);
  const challenge=await handler({requestContext:{http:{method:'GET'}},queryStringParameters:{'hub.mode':'subscribe','hub.verify_token':'verify-vendor-0123456789-0123456789','hub.challenge':'42'}});
  assert.equal((challenge as any).statusCode,200);assert.equal((challenge as any).body,'42');
});
test('AppSync vendor action ignores payload owner and requires identity; feature flag is fail closed',async()=>{
  const keys:any[]=[];
  const original=DynamoDBDocumentClient.prototype.send;
  (DynamoDBDocumentClient.prototype as any).send=async(c:any)=>{
    if(c instanceof GetCommand){keys.push(c.input.Key);return {};}
    if(c instanceof QueryCommand){keys.push(c.input.ExpressionAttributeValues);return {Items:[]};}
    throw Error('Unexpected write');
  };
  try{
    const r=await handler({info:{fieldName:'vendorAiAction'},identity:{sub:'seller-a'},arguments:{action:'status',payload:JSON.stringify({ownerId:'seller-b'})}});
    assert.deepEqual(JSON.parse(r as string),{binding:null,campaigns:[],partial:false});
    assert.equal(keys[0].pk,'VENDOR#seller-a');assert.equal(keys[1][':pk'],'VENDOR#seller-a');
    await assert.rejects(handler({info:{fieldName:'vendorAiAction'},arguments:{action:'status'}}),/UNAUTHENTICATED/);
    // The shape Amplify actually sends: the operation as event.fieldName, no info block.
    const amplify=await handler({fieldName:'vendorAiAction',identity:{sub:'seller-a'},arguments:{action:'status',payload:{}}});
    assert.deepEqual(JSON.parse(amplify as string),{binding:null,campaigns:[],partial:false});
    assert.equal((await handler(http({fieldName:'vendorAiAction',identity:{sub:'seller-b'},arguments:{action:'status'}})) as any).statusCode,200,'never from the public URL');
    process.env.VENDOR_AI_ENABLED='false';
    assert.equal((await handler(http({})) as any).statusCode,503);
    await assert.rejects(handler({mode:'vendor-ai-sweep'}),/VENDOR_AI_DISABLED/);
  }finally{process.env.VENDOR_AI_ENABLED='true';DynamoDBDocumentClient.prototype.send=original;}
});

test('signed vendor message is acknowledged after durable inbox insert; bad signature or wrong source cannot enqueue or work',async()=>{
  const original=DynamoDBDocumentClient.prototype.send;
  const saved=process.env.VENDOR_AI_INBOX_TABLE;
  process.env.VENDOR_AI_INBOX_TABLE='inbox-test';
  const rows=new Map<string,any>();
  let writes=0;
  (DynamoDBDocumentClient.prototype as any).send=async(c:any)=>{
    if(c instanceof GetCommand){
      const k=c.input.Key!;
      if(c.input.TableName==='inbox-test')return {Item:rows.get(k.pk+'|'+k.sk)};
      if(k.pk==='ROUTES'&&k.sk==='22')return {Item:{ownerId:'seller-a',accountId:'11'}};
      if(k.pk==='VENDOR#seller-a'&&k.sk==='BINDING')return {Item:{ownerId:'seller-a',accountId:'11',phoneId:'22',status:'ACTIVE'}};
    }
    if(c instanceof TransactWriteCommand){
      const put=c.input.TransactItems![0].Put!;
      assert.equal(put.TableName,'inbox-test');
      const i=put.Item!;rows.set(i.pk+'|'+i.sk,i);writes++;return {};
    }
    throw Error('Unexpected database request');
  };
  const body={object:'whatsapp_business_account',entry:[{id:'11',changes:[{field:'messages',value:{messaging_product:'whatsapp',metadata:{phone_number_id:'22'},messages:[{id:'wamid.test',from:'2348031234567',timestamp:String(Math.floor(Date.now()/1000)),type:'text',text:{body:'I need shoes'}}]}}]}]};
  try{
    assert.equal((await handler(http(body,false)) as any).statusCode,401);
    assert.equal(writes,0);
    assert.equal((await handler(http(body)) as any).statusCode,200);
    assert.equal(writes,1);
    assert.equal((await handler(http(body)) as any).statusCode,200);
    assert.equal(writes,1);
    await assert.rejects(handler({Records:[{eventSource:'aws:dynamodb',eventSourceARN:'forged',eventName:'INSERT'}]}),/INVALID_INBOX_SOURCE/);
  }finally{
    if(saved==null)delete process.env.VENDOR_AI_INBOX_TABLE;else process.env.VENDOR_AI_INBOX_TABLE=saved;
    DynamoDBDocumentClient.prototype.send=original;
  }
});
