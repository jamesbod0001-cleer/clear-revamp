import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createDynamoOutflowStore, reserveOutflow } from './outflow-reservations';

for (const t of ['Agreement', 'Payout', 'Refund', 'User', 'Milestone']) process.env[`MONEY_${t.toUpperCase()}_TABLE_NAME`] = t;

/** Just enough DynamoDB to exercise the store: consistent reads and the revision-guarded transaction. */
function fakeDynamo() {
  const tables: Record<string, Map<string, any>> = { Agreement: new Map(), Payout: new Map(), Refund: new Map(), User: new Map(), Milestone: new Map() };
  const calls: string[] = [];
  const send = async (cmd: any) => {
    const name = cmd.constructor.name, i = cmd.input;
    calls.push(name);
    if (name === 'GetCommand') return { Item: structuredClone(tables[i.TableName].get(i.Key.id)) };
    if (name === 'ScanCommand') return { Items: [...tables[i.TableName].values()].filter(r => r.agreementId === i.ExpressionAttributeValues[':a']).map(r => structuredClone(r)) };
    if (name === 'BatchGetCommand') {
      const Responses: any = {};
      for (const [t, req] of Object.entries<any>(i.RequestItems)) Responses[t] = req.Keys.map((k: any) => tables[t].get(k.id)).filter(Boolean).map((r: any) => structuredClone(r));
      return { Responses };
    }
    if (name === 'TransactWriteCommand') {
      const [upd, put] = i.TransactItems;
      const a = tables.Agreement.get(upd.Update.Key.id), v = upd.Update.ExpressionAttributeValues;
      const revOk = v[':revision'] === undefined ? a.settlementRevision == null : a.settlementRevision === v[':revision'];
      if (!revOk || a.status !== v[':status'] || tables[put.Put.TableName].has(put.Put.Item.id)) {
        const e: any = new Error('cancelled'); e.name = 'TransactionCanceledException'; e.CancellationReasons = [{ Code: 'ConditionalCheckFailed' }, { Code: 'None' }]; throw e;
      }
      a.settlementRevision = v[':next'];
      if (v[':pids']) { a.outflowPayoutIds = v[':pids']; a.outflowRefundIds = v[':rids']; }
      if (v[':newId']) { const f = /(\w+) = list_append/.exec(upd.Update.UpdateExpression)![1]; a[f] = [...a[f], ...v[':newId']]; }
      tables[put.Put.TableName].set(put.Put.Item.id, put.Put.Item);
      return {};
    }
    throw new Error(`unexpected ${name}`);
  };
  return { tables, calls, send };
}

test('a legacy agreement is scanned once, then reservations read only its own indexed rows', async () => {
  const d = fakeDynamo();
  d.tables.Agreement.set('a', { id: 'a', status: 'CANCELLED', currency: 'NGN', amount: 10000 });
  d.tables.Refund.set('old', { id: 'old', agreementId: 'a', amount: 4000, status: 'SUCCESSFUL', currency: 'NGN' });
  d.tables.Refund.set('other', { id: 'other', agreementId: 'b', amount: 99999, status: 'SUCCESSFUL', currency: 'NGN' });
  const client = { outflowStore: createDynamoOutflowStore(d.send) };
  const row = (id: string, amount: number) => ({ id, agreementId: 'a', amount, currency: 'NGN', status: 'PENDING' });

  await reserveOutflow(client, 'Refund', row('r1', 3000), 10000);
  assert.ok(d.calls.includes('ScanCommand'));
  assert.deepEqual(d.tables.Agreement.get('a').outflowRefundIds, ['old', 'r1']);
  assert.deepEqual(d.tables.Agreement.get('a').outflowPayoutIds, []);

  d.calls.length = 0;
  await reserveOutflow(client, 'Refund', row('r2', 3000), 10000);
  assert.ok(!d.calls.includes('ScanCommand'), 'indexed agreements are not scanned');
  assert.deepEqual(d.tables.Agreement.get('a').outflowRefundIds, ['old', 'r1', 'r2']);

  await assert.rejects(reserveOutflow(client, 'Refund', row('r3', 1), 10000), /OUTFLOW_EXCEEDS_VERIFIED_CHARGE/, 'indexed reads still see every committed outflow');
  d.tables.Refund.get('r2').status = 'FAILED';
  await reserveOutflow(client, 'Refund', row('r3', 3000), 10000);
});

test('an index that points at a missing row refuses instead of undercounting', async () => {
  const d = fakeDynamo();
  d.tables.Agreement.set('a', { id: 'a', status: 'CANCELLED', currency: 'NGN', amount: 10000, outflowPayoutIds: [], outflowRefundIds: ['ghost'] });
  const client = { outflowStore: createDynamoOutflowStore(d.send) };
  await assert.rejects(reserveOutflow(client, 'Refund', { id: 'r1', agreementId: 'a', amount: 100, currency: 'NGN', status: 'PENDING' }, 10000), /missing row/);
});

test('rider payout transaction checks the current parent hold and delivery binding atomically', async () => {
  process.env.MONEY_SHIPMENT_TABLE_NAME='Shipment';
  let transaction:any;
  const store=createDynamoOutflowStore(async command=>{transaction=command.input;return {};});
  await store.commit('Payout',{id:'ride-payout',agreementId:'fee',amount:100,currency:'NGN',status:'PENDING',createdAt:new Date().toISOString()},
    {agreement:{id:'fee',status:'PROCESSING_RELEASE',serviceKind:'RIDER_DELIVERY',deliveryParentAgreementId:'item',deliveryShipmentId:'shipment',senderId:'payer',recipientId:'rider',outflowPayoutIds:[],outflowRefundIds:[]},payouts:[],refunds:[]});
  assert.match(transaction.TransactItems[0].Update.ConditionExpression,/autoReleaseBlocked/);
  const parent=transaction.TransactItems.find((x:any)=>x.ConditionCheck?.Key.id==='item').ConditionCheck;
  assert.match(parent.ConditionExpression,/autoReleaseBlocked/);
  assert.equal(parent.ExpressionAttributeValues[':shipment'],'shipment');
  const shipment=transaction.TransactItems.find((x:any)=>x.ConditionCheck?.TableName==='Shipment').ConditionCheck;
  assert.equal(shipment.ExpressionAttributeValues[':fee'],'fee');
  assert.equal(shipment.ExpressionAttributeValues[':rider'],'rider');
});
