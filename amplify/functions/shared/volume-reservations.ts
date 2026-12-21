import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import { describeLimit, dayRowId, lagosDay, LimitExceededError, overLimitRowId } from './limits';
import { itemAmountOf } from './rules';

type Row = Record<string, any>;
type PayCodeCounter = { prior: Row | null; next: Row };
/** One person's use of one Lagos day's allowance (limits.ts dayRowId): the row as read, and as it will be. */
type DayUse = { prior: Row | null; next: Row };
export interface VolumeStore {
  getUser(id: string): Promise<Row | null>;
  getLedger(id: string): Promise<Row | null>;
  commit(changes: { user: Row; ledger: Row | null; nextUser: Row; nextLedger: Row; day?: DayUse }[], payCode?: PayCodeCounter): Promise<boolean>;
}
const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const same = (names: string[], row: Row, values: Row, aliases: Row, prefix: string) => names.map((name, i) => {
  const key = `#${prefix}${i}`, value = `:${prefix}${i}`; aliases[key] = name;
  if (row[name] == null) return `(attribute_not_exists(${key}) OR attribute_type(${key}, :nullType))`;
  values[value] = row[name]; return `${key} = ${value}`;
}).join(' AND ');
export const dynamoVolumeStore: VolumeStore = {
  async getUser(id) { return (await ddb.send(new GetCommand({ TableName: process.env.USER_TABLE_NAME!, Key: { id }, ConsistentRead: true }))).Item ?? null; },
  async getLedger(id) { return (await ddb.send(new GetCommand({ TableName: process.env.VOLUME_TABLE_NAME!, Key: { id }, ConsistentRead: true }))).Item ?? null; },
  async commit(changes, payCode) {
    const now = new Date().toISOString();
    const TransactItems: any[] = [];
    for (const { user, ledger, nextUser, nextLedger, day } of changes) {
      const values: Row = { ':nullType': 'NULL', ':used': nextUser.lifetimeVolume, ':held': nextUser.reservedVolume, ':at': now }, aliases: Row = {};
      const condition = same(['lifetimeVolume', 'reservedVolume', 'kycTier', 'secondIdAt', 'accountStatus'], user, values, aliases, 'u');
      // :nullType is only required for absent/null fields. DynamoDB rejects unused expression values.
      if (!condition.includes(':nullType')) delete values[':nullType'];
      TransactItems.push({ Update: { TableName: process.env.USER_TABLE_NAME!, Key: { id: user.id }, ConditionExpression: `attribute_exists(id) AND ${condition}`,
        UpdateExpression: 'SET lifetimeVolume = :used, reservedVolume = :held, updatedAt = :at', ExpressionAttributeNames: aliases, ExpressionAttributeValues: values } });
      const lv: Row = { ':nullType': 'NULL' }, ln: Row = {};
      const lc = ledger ? same(['status', 'amount', 'payCodeCounterId'], ledger, lv, ln, 'l') : 'attribute_not_exists(id)';
      if (!lc.includes(':nullType')) delete lv[':nullType'];
      TransactItems.push({ Put: { TableName: process.env.VOLUME_TABLE_NAME!, Item: { ...nextLedger, updatedAt: now, __typename: 'VolumeLedger' }, ConditionExpression: lc,
        ...(Object.keys(ln).length ? { ExpressionAttributeNames: ln } : {}), ...(Object.keys(lv).length ? { ExpressionAttributeValues: lv } : {}) } });
      // Today's use changes only if nobody else changed it since it was read: otherwise the whole transaction is
      // refused and updateVolume reads again. This is what stops two payments sharing one allowance.
      if (day) TransactItems.push({ Put: {
        TableName: process.env.VOLUME_TABLE_NAME!, Item: { ...day.next, updatedAt: now, __typename: 'VolumeLedger' },
        ...(day.prior ? { ConditionExpression: 'amount = :prior', ExpressionAttributeValues: { ':prior': day.prior.amount } }
          : { ConditionExpression: 'attribute_not_exists(id)' }),
      } });
    }
    if (payCode) {
      TransactItems.push({ Put: {
        TableName: process.env.VOLUME_TABLE_NAME!, Item: { ...payCode.next, updatedAt: now, __typename: 'VolumeLedger' },
        ...(payCode.prior ? { ConditionExpression: 'amount = :prior', ExpressionAttributeValues: { ':prior': payCode.prior.amount } }
          : { ConditionExpression: 'attribute_not_exists(id)' }),
      } });
    }
    try { await ddb.send(new TransactWriteCommand({ TransactItems })); return true; }
    catch (e: any) {
      if (e.name === 'TransactionCanceledException' && e.CancellationReasons?.some((r: any) => r.Code === 'ConditionalCheckFailed') && e.CancellationReasons.every((r: any) => ['None', 'ConditionalCheckFailed'].includes(r.Code))) return false;
      throw e;
    }
  },
};

/** Reserve both parties' headroom before creating a processor payment. A retry reuses the same hold.
 * COUNTED is permanent even after refunds; legacy rows without a status have already been counted.
 */
export async function updateVolume(agreement: Row, action: 'reserve' | 'count' | 'release', store: VolumeStore = dynamoVolumeStore, payCodeLimit?: number | null) {
  if (!agreement.id || !Number.isFinite(agreement.amount) || agreement.amount <= 0) throw new Error('INVALID_AMOUNT');
  const ids = [...new Set([agreement.senderId, agreement.recipientId].filter(Boolean))] as string[];
  // Only the item price counts toward a person's limit: delivery money passes through Cleer to the courier.
  const base = Math.round(itemAmountOf(agreement as any) * 100) / 100;
  const ownCourierPayment = ids.length === 1 && agreement.senderId === agreement.recipientId && base === 0 &&
    ['DELIVERY_SELLER', 'DELIVERY_TOPUP'].includes(agreement.serviceKind) && !!agreement.deliveryParentAgreementId;
  if (action === 'reserve' && ids.length !== 2 && !ownCourierPayment) throw new Error('PARTIES_REQUIRED');
  for (let attempt = 0; attempt < 8; attempt++) {
    const changes = [];
    let payCode: PayCodeCounter | undefined;
    for (const id of ids) {
      const user = await store.getUser(id), ledger = await store.getLedger(`${agreement.id}#${id}`);
      // A rider paid through their link has no account until they verify after delivery: there is no limit to hold
      // against yet, and the fee must still be payable. Anyone else without an account is an error.
      if (!user && agreement.serviceKind === 'RIDER_DELIVERY' && id === agreement.recipientId && id.startsWith('rider-')) continue;
      if (!user) throw new Error('USER_NOT_FOUND');
      const oldStatus = ledger ? (ledger.status ?? 'COUNTED') : null;
      if (oldStatus === 'COUNTED' || (action === 'release' && oldStatus !== 'RESERVED')) continue;
      // Edge-Limit-Mid "accept anyway": the seller accepted with part of the deal over their limit. Only the rest is
      // held against today's allowance; the carried part is counted later, before any payout (over-limit-hold.ts).
      const own = action === 'reserve' ? await ownShare(agreement, id, user, base, store) : base;
      // Counting or releasing a hold uses what was held (a hold made before this rule held the full amount).
      const amount = ledger && oldStatus === 'RESERVED' && action !== 'reserve' ? Number(ledger.amount) : own;
      if (ledger && ledger.amount !== own && oldStatus === 'RESERVED' && action === 'reserve') throw new Error('RESERVED_AMOUNT_CHANGED');
      const used = Math.max(0, user.lifetimeVolume ?? 0), held = Math.max(0, user.reservedVolume ?? 0);
      // Today's allowance (limits.ts): a hold uses it on the day it is made, and gives it back if released that day.
      const day = lagosDay(), dayRow = await store.getLedger(dayRowId(id, day));
      const today = Math.max(0, Number(dayRow?.amount ?? 0)), ownToday = oldStatus === 'RESERVED' && ledger?.day === day;
      if (action === 'reserve' || (action === 'count' && oldStatus !== 'RESERVED')) {
        if (['FROZEN', 'CLOSED'].includes(user.accountStatus)) throw Object.assign(new Error('ACCOUNT_RESTRICTED'), { userId: id });
        // A retry of the same hold is not a second use of today's allowance.
        const limit = describeLimit({ ...user, dayVolume: today - (ownToday ? amount : 0), dayVolumeDate: day });
        // A seller whose whole share was carried over the limit holds nothing today, so there is nothing to check.
        const exceeds = amount === 0 && own !== base ? false
          : limit.tier === 'PHONE' ? Math.round(amount * 100) >= Math.round(limit.remaining * 100) : Math.round(amount * 100) > Math.round(limit.remaining * 100);
        if (exceeds) throw new LimitExceededError(id, limit.tier, limit.remaining);
      }
      if (action === 'reserve' && oldStatus === 'RESERVED') continue;
      const nextUser = { ...user, lifetimeVolume: Math.round((used + (action === 'count' ? amount : 0)) * 100) / 100,
        reservedVolume: Math.round(Math.max(0, held + (action === 'reserve' ? amount : oldStatus === 'RESERVED' ? -amount : 0)) * 100) / 100 };
      const nextToday = Math.round(Math.max(0, today + (action === 'reserve' || (action === 'count' && oldStatus !== 'RESERVED') ? amount : action === 'release' && ownToday ? -amount : 0)) * 100) / 100;
      const dayUse: DayUse | undefined = nextToday === today ? undefined : { prior: dayRow, next: { id: dayRowId(id, day), userId: id,
        agreementId: `DAY#${day}`, amount: nextToday, status: 'COUNTED', createdAt: dayRow?.createdAt ?? new Date().toISOString() } };
      let payCodeCounterId = action === 'reserve' ? undefined : ledger?.payCodeCounterId;
      if (id === agreement.senderId && action === 'reserve' && payCodeLimit != null && agreement.paymentLinkId) {
        payCodeCounterId = `PAYCODE#${agreement.paymentLinkId}#${id}`;
        const prior = await store.getLedger(payCodeCounterId);
        const total = Math.round((Number(prior?.amount ?? 0) + base) * 100) / 100;
        if (total > payCodeLimit) throw new Error('PAY_CODE_LIMIT|This payment would exceed the total this pay code can accept from your account.');
        payCode = { prior, next: { id: payCodeCounterId, userId: id, agreementId: agreement.id,
          amount: total, status: 'RESERVED', createdAt: prior?.createdAt ?? new Date().toISOString() } };
      } else if (id === agreement.senderId && action === 'release' && payCodeCounterId) {
        const prior = await store.getLedger(payCodeCounterId);
        if (!prior) throw new Error('Pay-code reservation is unavailable');
        payCode = { prior, next: { ...prior, amount: Math.max(0, Math.round((prior.amount - amount) * 100) / 100) } };
      }
      changes.push({ user, ledger, nextUser, nextLedger: { id: `${agreement.id}#${id}`, userId: id, agreementId: agreement.id, amount,
        ...(payCodeCounterId ? { payCodeCounterId } : {}), day: action === 'reserve' ? day : ledger?.day ?? day,
        status: action === 'reserve' ? 'RESERVED' : action === 'count' ? 'COUNTED' : 'RELEASED', createdAt: ledger?.createdAt ?? new Date().toISOString() },
        ...(dayUse ? { day: dayUse } : {}) });
    }
    if (!changes.length || await store.commit(changes, payCode)) return;
    // Someone else's payment changed one of these accounts first (many buyers can pay a busy seller at the same
    // moment). Wait a short, random time before reading again, so the retries do not collide again.
    if (attempt < 7) await new Promise(resolve => setTimeout(resolve, Math.random() * Math.min(200, 25 * 2 ** attempt)));
  }
  throw new Error('ACCOUNT_LIMIT_BUSY|Please try again.');
}

/**
 * The part of a deal held against the seller's allowance when the buyer pays. Everyone else: the whole item price.
 * A seller who accepted anyway (an OVERLIMIT row the server wrote at acceptance, never the app) holds the price less
 * the carried part, and only while the carry is still waiting, the deal is one payout (not stages), the account's
 * limit is above nothing (where ID is required first, nobody unverified may be paid at all) and the carry is no more
 * than one day's limit. Otherwise the whole price is checked as usual, which refuses an over-limit payment.
 */
async function ownShare(agreement: Row, id: string, user: Row, base: number, store: VolumeStore): Promise<number> {
  if (id !== agreement.recipientId || agreement.senderId === agreement.recipientId || agreement.disbursementType === 'MILESTONES') return base;
  const carry = await store.getLedger(overLimitRowId(agreement.id, id));
  if (!carry || carry.status !== 'RESERVED' || carry.agreementId !== agreement.id || carry.userId !== id) return base;
  const carried = Math.round(Number(carry.amount) * 100) / 100;
  const cap = describeLimit(user).limit;
  if (!(carried > 0) || !(cap > 0) || carried > cap) return base;
  return Math.max(0, Math.round((base - carried) * 100) / 100);
}
