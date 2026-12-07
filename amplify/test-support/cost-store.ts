/** Atomic in-memory DocumentClient adapter for cost-control integration tests. */
export class CostStore {
 rows=new Map<string,any>(); commands:string[]=[];
 key(t:string,k:any){return t+'|'+JSON.stringify(Object.fromEntries(Object.entries(k).sort()));}
 async send(c:any):Promise<any>{
  this.commands.push(c.constructor.name);const a=c.input;
  const key=(t:string,k:any)=>this.key(t,k);
  if(c.constructor.name==='GetCommand')return{Item:structuredClone(this.rows.get(key(a.TableName,a.Key)))};
  if(c.constructor.name==='QueryCommand' && a.KeyConditionExpression.includes('bucket') && !a.KeyConditionExpression.includes('#bucket'))throw new Error('Reserved keyword: bucket');
  if(c.constructor.name==='QueryCommand')return{Items:[...this.rows.values()].filter(r=>r.scope===a.ExpressionAttributeValues[':scope']&&(!a.ExpressionAttributeValues[':from']||r.bucket>=a.ExpressionAttributeValues[':from'])).map(r=>structuredClone(r))};
  const apply=(x:any)=>{
   const v=x.ExpressionAttributeValues??{},k=x.Key??(x.Item.scope?{scope:x.Item.scope,bucket:x.Item.bucket}:{id:x.Item.id});const id=key(x.TableName,k),old=this.rows.get(id);
   if(x.ConditionExpression && ((x.ConditionExpression.includes('attribute_not_exists')&&old&&!x.ConditionExpression.includes(' OR '))||(v[':r']!==undefined&&old?.revision!==v[':r'])||(v[':available']!==undefined&&(old?.reservedMicroUsd??0)>v[':available'])||(v[':reserved']!==undefined&&old?.status!==v[':reserved'])))throw Object.assign(new Error('condition'),{name:'TransactionCanceledException'});
   if(x.Item){this.rows.set(id,structuredClone(x.Item));return;}
   const r={...old,...k};
   if(v[':one']!==undefined && x.ExpressionAttributeNames?.['#version'])r.version=(r.version??0)+1;
   if(v[':amount']!==undefined){r.reservedMicroUsd=(r.reservedMicroUsd??0)+v[':amount'];r.calls=(r.calls??0)+1;}
   if(v[':delta']!==undefined){r.reservedMicroUsd+=v[':delta'];r.inputTokens=(r.inputTokens??0)+v[':input'];r.outputTokens=(r.outputTokens??0)+v[':output'];}
   if(v[':status'])Object.assign(r,{status:v[':status'],inputTokens:v[':input'],outputTokens:v[':output'],estimatedMicroUsd:v[':cost']});
   this.rows.set(id,r);
  };
  if(c.constructor.name==='PutCommand'){apply(a);return{};}
  if(c.constructor.name==='TransactWriteCommand'){const before=structuredClone(this.rows);try{for(const t of a.TransactItems)apply(t.Put??t.Update);}catch(e){this.rows=before;throw e;}return{};}
  throw new Error('Unexpected command '+c.constructor.name);
 }
}
