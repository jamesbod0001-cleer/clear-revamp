import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, QueryCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
export type Row = { pk: string; sk: string; v: number; [k: string]: any };
export type Key = { pk: string; sk: string };
export type Change = { key: Key; before?: Row; after?: Omit<Row, 'v'>; check?: boolean };
export interface Store {
  get(key: Key): Promise<Row | undefined>;
  list(pk: string, prefix: string, limit: number, until?: string): Promise<{rows: Row[]; partial: boolean}>;
  commit(changes: Change[]): Promise<boolean>;
}
export class DynamoStore implements Store {
  constructor(private table = process.env.VENDOR_AI_TABLE, private db = DynamoDBDocumentClient.from(new DynamoDBClient({}), {marshallOptions:{removeUndefinedValues:true}})) {}
  private name() { if (!this.table) throw new Error('VENDOR_AI_NOT_READY'); return this.table; }
  async get(key: Key) { return (await this.db.send(new GetCommand({TableName:this.name(),Key:key,ConsistentRead:true}))).Item as Row|undefined; }
  async list(pk: string, prefix: string, limit: number, until?: string) {
    const r = await this.db.send(new QueryCommand({TableName:this.name(), ConsistentRead:true, Limit:limit,
      KeyConditionExpression: until ? 'pk = :pk AND sk BETWEEN :prefix AND :until' : 'pk = :pk AND begins_with(sk, :prefix)',
      ExpressionAttributeValues:{':pk':pk,':prefix':prefix,...(until?{':until':until}:{})}}));
    return {rows:(r.Items ?? []) as Row[],partial:!!r.LastEvaluatedKey};
  }
  async commit(changes: Change[]) {
    if (!changes.length || changes.length > 100 || new Set(changes.map(c=>c.key.pk+'\0'+c.key.sk)).size !== changes.length) throw new Error('INVALID_TRANSACTION');
    try {
      await this.db.send(new TransactWriteCommand({TransactItems:changes.map(c=>{
        const cond = c.before ? {ConditionExpression:'v = :version',ExpressionAttributeValues:{':version':c.before.v}} : {ConditionExpression:'attribute_not_exists(pk)'};
        if(c.check) return {ConditionCheck:{TableName:this.name(),Key:c.key,...cond}};
        if(!c.after) return {Delete:{TableName:this.name(),Key:c.key,...cond}};
        return {Put:{TableName:this.name(),Item:{...c.after,...c.key,v:(c.before?.v ?? 0)+1},...cond}};
      })}));
      return true;
    } catch(e:any) {
      if(e.name==='TransactionCanceledException' && e.CancellationReasons?.some((r:any)=>r.Code==='ConditionalCheckFailed') &&
        e.CancellationReasons.every((r:any)=>['None','ConditionalCheckFailed'].includes(r.Code))) return false;
      throw e;
    }
  }
}
