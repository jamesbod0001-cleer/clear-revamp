import { deliveryFeeOf, deliverySpentOf, payoutSendCost } from './rules';
import { collaboratorPayoutAmounts, isCollaboratorSettlement } from './collaborator-payouts';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { BatchGetCommand, DynamoDBDocumentClient, GetCommand, ScanCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';

type Row = Record<string, any>;
type Snapshot = { agreement: Row; payouts: Row[]; refunds: Row[] };
export interface OutflowStore {
  snapshot(agreementId: string): Promise<Snapshot>;
  commit(model: 'Payout' | 'Refund', record: Row, snapshot: Snapshot): Promise<boolean>;
}
const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}), { marshallOptions: { removeUndefinedValues: true } });
const table = (name: string) => {
  const value = process.env[`MONEY_${name.toUpperCase()}_TABLE_NAME`];
  if (!value) throw new Error(`Missing money table: ${name}`);
  return value;
};
type Send = (command: any) => Promise<any>;
/**
 * Every Payout/Refund is created by reserveOutflow, which records its id on the agreement in the same transaction.
 * Indexed agreements are read with a strongly consistent BatchGet of exactly those rows. Older agreements fall back
 * to a strongly consistent scan once; that commit stores the complete id lists, so later reservations skip the scan.
 * (A GSI query would be eventually consistent and could miss a committed outflow.)
 */
export function createDynamoOutflowStore(send: Send): OutflowStore {
  async function scan(model: string, agreementId: string) {
    const out: Row[] = []; let start: Record<string, any> | undefined;
    do {
      const page = await send(new ScanCommand({ TableName: table(model), ConsistentRead: true, ExclusiveStartKey: start,
        FilterExpression: 'agreementId = :a', ExpressionAttributeValues: { ':a': agreementId } }));
      out.push(...page.Items ?? []); start = page.LastEvaluatedKey;
    } while (start);
    return out;
  }
  async function getAll(model: string, ids: string[]) {
    const out: Row[] = [];
    for (let i = 0; i < ids.length; i += 100) {
      let keys: any = { [table(model)]: { Keys: ids.slice(i, i + 100).map(id => ({ id })), ConsistentRead: true } };
      for (let tries = 0; keys && Object.keys(keys).length; tries++) {
        if (tries > 8) throw new Error('Money rows could not be read');
        const page = await send(new BatchGetCommand({ RequestItems: keys }));
        out.push(...(page.Responses?.[table(model)] ?? []));
        keys = page.UnprocessedKeys;
      }
    }
    // An indexed id with no row means the index and table disagree: refuse rather than undercount.
    if (out.length !== new Set(ids).size) throw new Error('Money index references a missing row');
    return out;
  }
  return {
    async snapshot(agreementId) {
      // Read the revision BEFORE reading outflows. Any intervening reservation invalidates the eventual commit.
      const a = await send(new GetCommand({ TableName: table('Agreement'), Key: { id: agreementId }, ConsistentRead: true }));
      if (!a.Item) throw new Error('Agreement missing for money reservation');
      const indexed = Array.isArray(a.Item.outflowPayoutIds) && Array.isArray(a.Item.outflowRefundIds);
      const [payouts, refunds] = indexed
        ? await Promise.all([getAll('Payout', a.Item.outflowPayoutIds), getAll('Refund', a.Item.outflowRefundIds)])
        : await Promise.all([scan('Payout', agreementId), scan('Refund', agreementId)]);
      return { agreement: a.Item, payouts, refunds };
    },
    async commit(model, record, s) {
      const a = s.agreement, revision = a.settlementRevision;
      const values: Row = { ':status': a.status, ':next': (revision ?? 0) + 1, ':at': record.createdAt };
      let condition = '#status = :status AND ' + (revision == null ? '(attribute_not_exists(settlementRevision) OR attribute_type(settlementRevision, :nullType))' : 'settlementRevision = :revision');
      if (revision != null) values[':revision'] = revision; else values[':nullType'] = 'NULL';
      if (model === 'Payout' && !record.milestoneId) { condition += ' AND releaseEligibleAt <= :at'; }
      if (model === 'Payout') { condition += ' AND (attribute_not_exists(payoutHold) OR payoutHold <> :held) AND (attribute_not_exists(autoReleaseBlocked) OR autoReleaseBlocked <> :held)'; values[':held'] = true; }
      if (model === 'Payout' && !record.milestoneId && a.collaboratorPayoutPlan) {
        condition += ' AND collaboratorPayoutPlan = :plan';
        values[':plan'] = a.collaboratorPayoutPlan;
        if (a.statusReason != null) {
          condition += ' AND statusReason = :reason';
          values[':reason'] = a.statusReason;
        } else {
          condition += ' AND (attribute_not_exists(statusReason) OR attribute_type(statusReason, :reasonNull))';
          values[':reasonNull'] = 'NULL';
        }
      }
      if (model === 'Payout' && !record.milestoneId && a.collaboratorPayoutPlan == null) {
        condition += ' AND (attribute_not_exists(collaboratorPayoutPlan) OR attribute_type(collaboratorPayoutPlan, :planNull))';
        values[':planNull'] = 'NULL';
      }
      const field = model === 'Payout' ? 'outflowPayoutIds' : 'outflowRefundIds';
      let update = 'SET settlementRevision = :next, updatedAt = :at';
      if (Array.isArray(a.outflowPayoutIds) && Array.isArray(a.outflowRefundIds)) {
        update += `, ${field} = list_append(${field}, :newId)`; values[':newId'] = [record.id];
      } else {
        // First indexed reservation: the revision condition guarantees the scanned rows are complete.
        values[':pids'] = [...s.payouts.map(r => r.id), ...(model === 'Payout' ? [record.id] : [])];
        values[':rids'] = [...s.refunds.map(r => r.id), ...(model === 'Refund' ? [record.id] : [])];
        update += ', outflowPayoutIds = :pids, outflowRefundIds = :rids';
      }
      const items: any[] = [
        { Update: { TableName: table('Agreement'), Key: { id: a.id }, ConditionExpression: condition,
          UpdateExpression: update, ExpressionAttributeNames: { '#status': 'status' }, ExpressionAttributeValues: values } },
        { Put: { TableName: table(model), Item: { ...record, __typename: model, updatedAt: record.createdAt }, ConditionExpression: 'attribute_not_exists(id)' } },
      ];
      if (model === 'Payout' && a.recipientId) items.push({ ConditionCheck: { TableName: table('User'), Key: { id: a.recipientId },
        ConditionExpression: 'attribute_exists(id) AND (attribute_not_exists(accountStatus) OR (accountStatus <> :frozen AND accountStatus <> :closed)) AND (attribute_not_exists(firstPayoutHoldUntil) OR attribute_type(firstPayoutHoldUntil, :nullType) OR firstPayoutHoldUntil <= :now)',
        ExpressionAttributeValues: { ':frozen': 'FROZEN', ':closed': 'CLOSED', ':nullType': 'NULL', ':now': record.createdAt } } });
      if (model === 'Payout' && record.payeeId && record.payeeId !== a.recipientId) {
        items.push({ ConditionCheck: { TableName: table('User'), Key: { id: record.payeeId },
          ConditionExpression: 'isPhoneVerified = :verified AND kycTier IN (:nin, :business) AND (attribute_not_exists(accountStatus) OR (accountStatus <> :frozen AND accountStatus <> :closed)) AND (attribute_not_exists(firstPayoutHoldUntil) OR attribute_type(firstPayoutHoldUntil, :nullType) OR firstPayoutHoldUntil <= :now)',
          ExpressionAttributeValues: { ':verified': true, ':nin': 'NIN', ':business': 'BUSINESS', ':frozen': 'FROZEN', ':closed': 'CLOSED', ':nullType': 'NULL', ':now': record.createdAt } } });
        items.push({ ConditionCheck: { TableName: table('PayoutDestination'),
          Key: { accountNumber: record.recipientAccountNumber, bankCode: record.recipientBankCode },
          ConditionExpression: 'userId = :payee AND currency = :currency',
          ExpressionAttributeValues: { ':payee': record.payeeId, ':currency': record.currency } } });
      }
      if (model === 'Payout' && a.serviceKind === 'RIDER_DELIVERY') {
        if (!a.deliveryParentAgreementId || !a.deliveryShipmentId || a.deliveryParentAgreementId === a.id) throw new Error('Invalid rider settlement binding');
        items.push({ ConditionCheck: { TableName: table('Agreement'), Key: { id: a.deliveryParentAgreementId },
          // A fee paid from the buyer's delivery money also needs that money still set aside for exactly this fee, in the
          // same write as the payout.
          ConditionExpression: 'attribute_exists(id) AND #status <> :disputed AND activeShipmentId = :shipment AND (attribute_not_exists(payoutHold) OR payoutHold <> :held) AND (attribute_not_exists(autoReleaseBlocked) OR autoReleaseBlocked <> :held)'
            + (a.riderFeeSource === 'HELD_DELIVERY' ? ' AND deliveryRiderFeeId = :thisFee AND (deliveryFeeState = :booked OR deliveryFeeState = :returned)' : ''),
          ExpressionAttributeNames: { '#status': 'status' }, ExpressionAttributeValues: { ':disputed':'DISPUTED', ':shipment':a.deliveryShipmentId, ':held':true,
            ...(a.riderFeeSource === 'HELD_DELIVERY' ? { ':thisFee': a.id, ':booked': 'BOOKED', ':returned': 'RETURNED' } : {}) } } });
        // The rider's own fee: delivered, or brought back to the seller (they did the trip; rider-payments.ts).
        // The extra for a second trip (rider-extra.ts): only once delivered, and only to the rider on this job.
        const extra = String(a.id).startsWith('ride-extra-');
        items.push({ ConditionCheck: { TableName: table('Shipment'), Key: { id:a.deliveryShipmentId },
          ConditionExpression: extra ? 'riderUserId = :rider AND (#status = :delivered OR #status = :confirmed)'
            : 'riderFeeAgreementId = :fee AND riderUserId = :rider AND orderedById = :payer AND (#status = :delivered OR #status = :confirmed OR #status = :returned)',
          ExpressionAttributeNames: {'#status':'status'}, ExpressionAttributeValues: extra ? {':rider':a.recipientId,':delivered':'DELIVERED',':confirmed':'CONFIRMED'}
            : {':fee':a.id,':rider':a.recipientId,':payer':a.senderId,':delivered':'DELIVERED',':confirmed':'CONFIRMED',':returned':'RETURNED'} } });
      }
      if (model === 'Payout' && record.milestoneId) items.push({ ConditionCheck: { TableName: table('Milestone'), Key: { id: record.milestoneId },
        ConditionExpression: 'agreementId = :a AND #status = :processing AND releaseEligibleAt <= :now', ExpressionAttributeNames: { '#status': 'status' },
        ExpressionAttributeValues: { ':a': a.id, ':processing': 'PROCESSING_RELEASE', ':now': record.createdAt } } });
      try { await send(new TransactWriteCommand({ TransactItems: items })); return true; }
      catch (e: any) {
        if (e.name === 'TransactionCanceledException' && e.CancellationReasons?.some((r: any) => r.Code === 'ConditionalCheckFailed') && e.CancellationReasons.every((r: any) => ['None', 'ConditionalCheckFailed'].includes(r.Code))) return false;
        throw e;
      }
    },
  };
}
export const dynamoOutflowStore: OutflowStore = createDynamoOutflowStore(command => ddb.send(command));
export function moneyKobo(value: unknown): number {
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0 || !Number.isSafeInteger(Math.round(value * 100)) || Math.abs(value * 100 - Math.round(value * 100)) > 0.00001) throw new Error('Invalid money amount');
  return Math.round(value * 100);
}
const committed = (rows: Row[]) => rows.filter(r => ['PENDING', 'SUCCESSFUL'].includes(r.status)).reduce((n, r) => n + moneyKobo(r.amount), 0);
/** A serializable capacity check and immutable PENDING claim precede every provider money-out call.
 * Strong reads include legacy rows; the revision check prevents two scans from spending the same headroom.
 */
export async function reserveOutflow(client: any, model: 'Payout' | 'Refund', input: Row, verifiedChargeAmount: number) {
  const store: OutflowStore = client.outflowStore ?? dynamoOutflowStore;
  const amount = moneyKobo(input.amount), charged = moneyKobo(verifiedChargeAmount);
  if (amount <= 0 || input.status !== 'PENDING' || !input.id) throw new Error('Invalid money reservation');
  const record: Row = { ...input, lastUpdatedBy: input.lastUpdatedBy ?? 'SYSTEM:OUTFLOW_RESERVATION', createdAt: new Date().toISOString() };
  for (let attempt = 0; attempt < 8; attempt++) {
    const s = await store.snapshot(input.agreementId), a = s.agreement;
    if (s.payouts.some(r => r.id === input.id) || s.refunds.some(r => r.id === input.id)) return { data: null, errors: ['ALREADY_RESERVED'] };
    if (input.currency !== a.currency || [...s.payouts, ...s.refunds].some(r => r.currency && r.currency !== a.currency)) throw new Error('Money currency mismatch');
    const paid = committed(s.payouts), refunded = committed(s.refunds);
    if (paid + refunded + amount > charged) throw new Error('OUTFLOW_EXCEEDS_VERIFIED_CHARGE');
    if (model === 'Payout') {
      const allowed = input.milestoneId ? ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'] : ['PROCESSING_RELEASE'];
      if (!allowed.includes(a.status) || a.payoutHold || a.autoReleaseBlocked || (!input.milestoneId && (!Number.isFinite(Date.parse(a.releaseEligibleAt)) || Date.parse(a.releaseEligibleAt) > Date.now()))) throw new Error('PAYOUT_STATE_CHANGED');
      const split = !input.milestoneId && isCollaboratorSettlement(a);
      if (split !== !!input.payeeId) throw new Error('PAYOUT_PLAN_CHANGED');
      const priorShares = s.payouts.filter(p => !p.milestoneId && ['PENDING', 'SUCCESSFUL'].includes(p.status));
      if (!input.milestoneId && priorShares.some(p => !!p.payeeId !== split)) throw new Error('PAYOUT_PLAN_CHANGED');
      if (split) {
        const payee = collaboratorPayoutAmounts(a).find(p => p.id === input.payeeId);
        // A collaborator is sent exactly their share less the bank transfer charge for it (recorded on the row as `fee`).
        const sendCost = moneyKobo(Number(input.fee ?? 0) || 0);
        if (!payee?.meetsMinimum || amount > moneyKobo(payee.amount) ||
          (input.payeeId !== a.recipientId && (amount + sendCost !== moneyKobo(payee.amount) || sendCost !== moneyKobo(payoutSendCost(payee.amount))))) throw new Error('PAYOUT_SHARE_MISMATCH');
        if (priorShares.some(p => p.payeeId === input.payeeId || p.status === 'PENDING')) {
          return { data: null, errors: ['ALREADY_RESERVED'] };
        }
      }
      if (paid + amount > moneyKobo(a.amount)) throw new Error('PAYOUT_EXCEEDS_PRINCIPAL');
    } else {
      // At release, money goes back to the buyer only for a dispute split, a trip-back settlement or a courier fee that was held but never used.
      // A carrier price the seller entered is theirs once they shipped (tracking added); before that it is unused.
      const unusedDelivery = a.deliveryFeeState === 'RETURNED' || (a.deliveryFeeState === 'SELLER_SHIPS' && a.activeShipmentId) ? 0 : deliveryFeeOf(a) - deliverySpentOf(a);
      // A trip-back settlement (rider-trip-back.ts) refunds the buyer everything but the seller's trip back.
      const releaseRefund = a.status === 'PROCESSING_RELEASE' && (/^(?:SPLIT|TRIPBACK):/.test(a.statusReason ?? '') || (unusedDelivery > 0 && amount <= moneyKobo(unusedDelivery)));
      const failed = input.retriesRefundId && s.refunds.find(r => r.id === input.retriesRefundId);
      const retry = a.status === 'RELEASED' && failed && failed.status === 'FAILED' && String(failed.lastUpdatedBy ?? '').startsWith('REFUND_RETRY_APPROVED:') &&
        String(failed.id).startsWith(`REF-${a.id}-SPLIT`) && input.id === `${failed.id}-RETRY` &&
        failed.chargeId === input.chargeId && failed.transactionId === input.transactionId &&
        moneyKobo(failed.amount) === amount &&
        !s.refunds.some(r => r.id !== failed.id && ['PENDING', 'SUCCESSFUL'].includes(r.status) && String(r.id).startsWith(`REF-${a.id}-SPLIT`));
      if (!['CANCELLED', 'REJECTED'].includes(a.status) && !releaseRefund && !retry) throw new Error('REFUND_STATE_CHANGED');
      if (s.payouts.some(p => p.payeeId && ['PENDING', 'SUCCESSFUL'].includes(p.status))) throw new Error('REFUND_REQUIRES_SPLIT_PAYOUT_REVIEW');
    }
    if (await store.commit(model, record, s)) return { data: record, errors: undefined };
  }
  throw new Error('Money reservation conflicted; retry required');
}
