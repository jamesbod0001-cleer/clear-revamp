/**
 * One-time testing bootstrap. Never scheduled. Stream projection must already be deployed.
 * OVERVIEW_RECOMPUTE=true rebuilds every entity's metrics from a fresh scan (needed once after new metrics are added,
 * e.g. waiting-on-buyer, time to release, fees waived), instead of skipping entities that already have a projection.
 */
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, ScanCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { projectOverview, OVERVIEW_KINDS } from '../amplify/functions/shared/overview-rollup';
async function main(){
const api=process.env.OVERVIEW_SOURCE_API_ID;
if(api!=='lcq52hc3hfgvdjlwgrpy4dksay')throw new Error('Testing API ID required');
if(!process.env.OVERVIEW_PROJECTION_TABLE||!process.env.OVERVIEW_AGGREGATE_TABLE)throw new Error('Rollup tables required');
const db=DynamoDBDocumentClient.from(new DynamoDBClient({region:'eu-west-1'}),{marshallOptions:{removeUndefinedValues:true}});
async function* rows(kind:string,fields:string[]){let key:any;do{const names=Object.fromEntries(fields.map((f,i)=>['#f'+i,f]));const r=await db.send(new ScanCommand({TableName:kind+'-'+api+'-NONE',ProjectionExpression:Object.keys(names).join(','),ExpressionAttributeNames:names,ExclusiveStartKey:key,Limit:100}));for(const row of r.Items??[])yield row;key=r.LastEvaluatedKey;}while(key);}
const history=new Map<string,string[]>();
for await(const h of rows('StatusHistory',['entityType','entityId','oldStatus','newStatus']))if(h.entityType==='AGREEMENT')history.set(h.entityId,[...(history.get(h.entityId)??[]),h.oldStatus,h.newStatus].filter(Boolean));
for(const kind of OVERVIEW_KINDS){let count=0;const fields=['id','createdAt','status',...(kind==='Agreement'?['amount','category','acceptedAt','fundedAt','releasedAt','initiatorRole','feeWaived']:kind==='Transaction'?['amount','type','cleerFee','gatewayFee','paymentMethodType']:kind==='ExceptionCase'?['severity']:[])];for await(const row of rows(kind,fields)){await projectOverview(kind,row,{},undefined,'',db,undefined,history.get(row.id)??[],process.env.OVERVIEW_RECOMPUTE==='true');count++;}console.info(kind,count);}
await db.send(new UpdateCommand({TableName:process.env.OVERVIEW_PROJECTION_TABLE,Key:{id:'META'},UpdateExpression:'SET ready = :ready',ExpressionAttributeValues:{':ready':true}}));
console.info('Overview initialized');

}
main().catch(error=>{console.error(error);process.exitCode=1;});
