import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import type { TransactWriteCommandInput } from '@aws-sdk/lib-dynamodb';

const db = DynamoDBDocumentClient.from(new DynamoDBClient({}), {
  marshallOptions: { removeUndefinedValues: true },
});

type Agreement = {
  id: string;
  status: string;
  storefrontListingId: string;
  storefrontQuantity: number;
};
type Patch = Record<string, string | boolean>;

/** The items inside a bundle listing, or null for an ordinary listing. At most 5 parts, 1–10 of each. */
export function bundlePartsOf(listing: { bundleItems?: unknown } | null | undefined): { listingId: string; quantity: number }[] | null {
  const raw = Array.isArray(listing?.bundleItems) ? listing!.bundleItems as any[] : [];
  const parts = raw.filter(p => typeof p?.listingId === 'string' && Number.isInteger(p?.quantity) && p.quantity >= 1 && p.quantity <= 10)
    .map(p => ({ listingId: p.listingId as string, quantity: p.quantity as number }));
  return parts.length >= 2 && parts.length <= 5 && parts.length === raw.length ? parts : null;
}

type Send = (command: GetCommand | TransactWriteCommand) => Promise<{ Item?: Record<string, any> } | void>;

const sendStockCommand: Send = async command => {
  if (command instanceof GetCommand) return db.send(command);
  await db.send(command);
};

export function storefrontStockStore(
  send = sendStockCommand,
  agreementTable = process.env.STOCK_AGREEMENT_TABLE_NAME,
  listingTable = process.env.STOCK_LISTING_TABLE_NAME,
) {
  /** A bundle is paid for: every item must still be on sale with enough stock, and each tracked item is reserved
   *  in the same transaction as the deal moving on. What was taken is recorded on the deal for refunds. */
  async function settleBundle(agreement: Agreement, listing: Record<string, any>, parts: { listingId: string; quantity: number }[],
    quantity: number, funded: Patch, cancelled: Patch): Promise<boolean> {
    const comps = await Promise.all(parts.map(async part => ({
      ...part, need: part.quantity * quantity,
      item: (await send(new GetCommand({ TableName: listingTable, Key: { id: part.listingId }, ConsistentRead: true })))?.Item,
    })));
    const available = listing.active === true && comps.every(c => c.item?.active === true && c.item.ownerId === listing.ownerId
      && (c.item.stock == null || (Number.isInteger(c.item.stock) && c.item.stock >= c.need)));
    const reserved = available ? comps.filter(c => c.item!.stock != null).map(c => ({ listingId: c.listingId, quantity: c.need })) : [];
    const patch: Patch = available
      ? { ...funded, ...(reserved.length ? { storefrontStockReserved: true, storefrontReservedItems: JSON.stringify(reserved) } : {}) }
      : cancelled;
    const updated = new Date().toISOString();
    const names: Record<string, string> = { '#current': 'status', '#updated': 'updatedAt' };
    const values: Record<string, string | number | boolean> = { ':old': agreement.status, ':updated': updated };
    const assignments = Object.entries(patch).map(([field, value], index) => {
      names[`#f${index}`] = field;
      values[`:v${index}`] = value;
      return `#f${index} = :v${index}`;
    });
    const items: NonNullable<TransactWriteCommandInput['TransactItems']> = [
      { Update: {
        TableName: agreementTable, Key: { id: agreement.id }, ConditionExpression: '#current = :old',
        UpdateExpression: `SET ${assignments.join(', ')}, #updated = :updated`,
        ExpressionAttributeNames: names, ExpressionAttributeValues: values,
      } },
    ];
    // Cancelling changes no stock, so only a sale needs the items checked (all are active and owned here).
    if (available) items.push({ ConditionCheck: {
      TableName: listingTable, Key: { id: listing.id }, ConditionExpression: '#active = :active',
      ExpressionAttributeNames: { '#active': 'active' }, ExpressionAttributeValues: { ':active': true },
    } });
    for (const c of available ? comps : []) {
      const stock = c.item!.stock;
      const condition = {
        TableName: listingTable, Key: { id: c.listingId },
        ConditionExpression: stock == null ? '(attribute_not_exists(#stock) OR attribute_type(#stock, :null)) AND #active = :active' : '#stock = :stock AND #active = :active',
        ExpressionAttributeNames: { '#stock': 'stock', '#active': 'active' },
        ExpressionAttributeValues: { ':active': true, ...(stock == null ? { ':null': 'NULL' } : { ':stock': stock }) },
      };
      if (stock != null) {
        items.push({ Update: {
          ...condition,
          UpdateExpression: 'SET #stock = :remaining, #updated = :updated',
          ExpressionAttributeNames: { ...condition.ExpressionAttributeNames, '#updated': 'updatedAt' },
          ExpressionAttributeValues: { ...condition.ExpressionAttributeValues, ':remaining': stock - c.need, ':updated': updated },
        } });
      } else {
        items.push({ ConditionCheck: condition });
      }
    }
    await send(new TransactWriteCommand({ TransactItems: items }));
    return available;
  }

  return {
    async countSale(agreement: { id: string; storefrontListingId: string; storefrontQuantity?: number }) {
      if (!agreementTable || !listingTable) throw new Error('Storefront stock tables are unavailable');
      const current = (await send(new GetCommand({
        TableName: agreementTable, Key: { id: agreement.id }, ConsistentRead: true,
      })))?.Item;
      if (current?.storefrontSaleCountedAt || current?.status !== 'RELEASED') return;
      const key = { id: agreement.storefrontListingId };
      const listing = (await send(new GetCommand({ TableName: listingTable, Key: key, ConsistentRead: true })))?.Item;
      if (!listing) return;
      const legacy = agreement.storefrontQuantity == null;
      const legacyStock = legacy ? listing.stock : null;
      const missingStockCondition = '(attribute_not_exists(#stock) OR attribute_type(#stock, :null))';
      const stockCondition = !legacy ? '' : ` AND ${legacyStock == null ? missingStockCondition : '#stock = :stock'}`;
      const countIsNull = listing.soldCount === null;
      const now = new Date().toISOString();
      const fields = 'SET updatedAt = :now' + (legacyStock != null ? ', #stock = :remaining' : '');
      const sold = countIsNull ? ', soldCount = :quantity' : ' ADD soldCount :quantity';
      await send(new TransactWriteCommand({ TransactItems: [
        { Update: {
          TableName: agreementTable, Key: { id: agreement.id },
          ConditionExpression: '#status = :released AND attribute_not_exists(storefrontSaleCountedAt)',
          UpdateExpression: 'SET storefrontSaleCountedAt = :now, updatedAt = :now',
          ExpressionAttributeNames: { '#status': 'status' },
          ExpressionAttributeValues: { ':released': 'RELEASED', ':now': now },
        } },
        { Update: {
          TableName: listingTable, Key: key,
          ConditionExpression: 'attribute_exists(id)' + stockCondition
            + (countIsNull ? ' AND attribute_type(soldCount, :null)' : ''),
          UpdateExpression: fields + sold,
          ...(legacy ? { ExpressionAttributeNames: { '#stock': 'stock' } } : {}),
          ExpressionAttributeValues: {
            ':now': now, ':quantity': agreement.storefrontQuantity ?? 1,
            ...((legacy && legacyStock == null) || countIsNull ? { ':null': 'NULL' } : {}),
            ...(legacyStock != null ? { ':stock': legacyStock, ':remaining': Math.max(0, legacyStock - 1) } : {}),
          },
        } },
      ] }));
    },
    async restoreAfterRefund(refund: { status?: string; agreementId: string; cancelReason?: string; currency?: string; amount: number; paidAmount?: number; feeKept?: number }) {
      if (refund.status !== 'SUCCESSFUL' || !refund.cancelReason || !Number.isFinite(refund.paidAmount) ||
          !(refund.paidAmount! > 0) || !Number.isFinite(refund.amount) ||
          Math.round((refund.amount + (refund.feeKept ?? 0)) * 100) < Math.round(refund.paidAmount! * 100)) return;
      if (!agreementTable || !listingTable) throw new Error('Storefront stock tables are unavailable');
      const agreementKey = { id: refund.agreementId };
      const a = (await send(new GetCommand({ TableName: agreementTable, Key: agreementKey, ConsistentRead: true })))?.Item;
      if (!a?.storefrontStockReserved || a.storefrontStockRestoredAt || a.storefrontSaleCountedAt ||
          !['CANCELLED', 'REJECTED'].includes(a.status) || a.cancelReason !== refund.cancelReason || a.currency !== refund.currency ||
          (a.bookingStartsAt && Date.parse(a.bookingStartsAt) <= Date.now())) return;
      if (a.storefrontReservedItems) {
        // A bundle: put back exactly what was taken from each item on payment.
        let taken: { listingId: string; quantity: number }[] = [];
        try { taken = JSON.parse(a.storefrontReservedItems); } catch { return; }
        if (!Array.isArray(taken) || !taken.length || taken.length > 5) return;
        const now = new Date().toISOString();
        const items: NonNullable<TransactWriteCommandInput['TransactItems']> = [{ Update: {
          TableName: agreementTable, Key: agreementKey,
          ConditionExpression: '#status = :status AND cancelReason = :reason AND storefrontStockReserved = :reserved AND attribute_not_exists(storefrontStockRestoredAt)',
          UpdateExpression: 'SET storefrontStockRestoredAt = :now, updatedAt = :now',
          ExpressionAttributeNames: { '#status': 'status' },
          ExpressionAttributeValues: { ':status': a.status, ':reason': a.cancelReason, ':reserved': true, ':now': now },
        } }];
        for (const part of taken) {
          if (typeof part?.listingId !== 'string' || !Number.isInteger(part?.quantity) || part.quantity < 1 || part.quantity > 1000) return;
          const item = (await send(new GetCommand({ TableName: listingTable, Key: { id: part.listingId }, ConsistentRead: true })))?.Item;
          if (!item || !Number.isInteger(item.stock)) continue; // deleted or no longer tracked: nothing to put back
          items.push({ Update: {
            TableName: listingTable, Key: { id: part.listingId }, ConditionExpression: '#stock = :stock',
            UpdateExpression: 'SET #stock = :restored, updatedAt = :now',
            ExpressionAttributeNames: { '#stock': 'stock' },
            ExpressionAttributeValues: { ':stock': item.stock, ':restored': item.stock + part.quantity, ':now': now },
          } });
        }
        try {
          await send(new TransactWriteCommand({ TransactItems: items }));
        } catch (error) {
          const latest = (await send(new GetCommand({ TableName: agreementTable, Key: agreementKey, ConsistentRead: true })))?.Item;
          if (!latest?.storefrontStockRestoredAt) throw error;
        }
        return;
      }
      const listingKey = { id: a.storefrontListingId };
      const listing = (await send(new GetCommand({ TableName: listingTable, Key: listingKey, ConsistentRead: true })))?.Item;
      if (!listing || !Number.isInteger(listing.stock) || !Number.isInteger(a.storefrontQuantity) ||
          a.storefrontQuantity < 1 || a.storefrontQuantity > 100) return;
      if (listing.stock + a.storefrontQuantity > 2_147_483_647) throw new Error('Storefront stock would exceed the supported count');
      const now = new Date().toISOString();
      try {
        await send(new TransactWriteCommand({ TransactItems: [
          { Update: {
            TableName: agreementTable, Key: agreementKey,
            ConditionExpression: '#status = :status AND cancelReason = :reason AND storefrontStockReserved = :reserved AND attribute_not_exists(storefrontStockRestoredAt)',
            UpdateExpression: 'SET storefrontStockRestoredAt = :now, updatedAt = :now',
            ExpressionAttributeNames: { '#status': 'status' },
            ExpressionAttributeValues: { ':status': a.status, ':reason': a.cancelReason, ':reserved': true, ':now': now },
          } },
          { Update: {
            TableName: listingTable, Key: listingKey, ConditionExpression: '#stock = :stock',
            UpdateExpression: 'SET #stock = :restored, updatedAt = :now',
            ExpressionAttributeNames: { '#stock': 'stock' },
            ExpressionAttributeValues: { ':stock': listing.stock, ':restored': listing.stock + a.storefrontQuantity, ':now': now },
          } },
        ] }));
      } catch (error) {
        const latest = (await send(new GetCommand({ TableName: agreementTable, Key: agreementKey, ConsistentRead: true })))?.Item;
        if (!latest?.storefrontStockRestoredAt) throw error;
      }
    },
    async settle(agreement: Agreement, funded: Patch, cancelled: Patch): Promise<boolean> {
      if (!agreementTable || !listingTable) throw new Error('Storefront stock tables are unavailable');
      const quantity = agreement.storefrontQuantity;
      if (!Number.isInteger(quantity) || quantity < 1 || quantity > 100) throw new Error('Invalid storefront order quantity');
      const key = { id: agreement.storefrontListingId };
      const { Item: listing } = (await send(new GetCommand({ TableName: listingTable, Key: key, ConsistentRead: true }))) ?? {};
      const parts = bundlePartsOf(listing);
      if (listing && parts) return settleBundle(agreement, listing, parts, quantity, funded, cancelled);
      const stock = listing?.stock;
      const available = listing?.active === true
        && (stock == null || (Number.isInteger(stock) && stock >= quantity));
      const tracked = available && stock != null;

      const patch = available ? { ...funded, ...(tracked ? { storefrontStockReserved: true } : {}) } : cancelled;
      const names: Record<string, string> = { '#current': 'status', '#updated': 'updatedAt' };
      const values: Record<string, string | number | boolean> = { ':old': agreement.status, ':updated': new Date().toISOString() };
      const assignments = Object.entries(patch).map(([field, value], index) => {
        names[`#f${index}`] = field;
        values[`:v${index}`] = value;
        return `#f${index} = :v${index}`;
      });
      const items: NonNullable<TransactWriteCommandInput['TransactItems']> = [
        { Update: {
          TableName: agreementTable, Key: { id: agreement.id }, ConditionExpression: '#current = :old',
          UpdateExpression: `SET ${assignments.join(', ')}, #updated = :updated`,
          ExpressionAttributeNames: names, ExpressionAttributeValues: values,
        } },
      ];
      if (!listing) {
        items.push({ ConditionCheck: {
          TableName: listingTable, Key: key, ConditionExpression: 'attribute_not_exists(id)',
        } });
      } else {
        const listingNames = { '#stock': 'stock', '#active': 'active' };
        const listingValues = {
          ...(stock != null ? { ':stock': stock } : {}),
          ...(listing.active != null ? { ':active': listing.active } : {}),
        };
        const snapshot = {
          TableName: listingTable, Key: key,
          ConditionExpression: [
            'attribute_exists(id)',
            stock == null ? '(attribute_not_exists(#stock) OR attribute_type(#stock, :null))' : '#stock = :stock',
            listing.active == null ? '(attribute_not_exists(#active) OR attribute_type(#active, :null))' : '#active = :active',
          ].join(' AND '),
          ExpressionAttributeNames: listingNames,
          ExpressionAttributeValues: { ...listingValues, ...(stock == null || listing.active == null ? { ':null': 'NULL' } : {}) },
        };
        if (tracked) {
          items.push({ Update: {
            ...snapshot,
            UpdateExpression: 'SET #stock = :remaining, #updated = :updated',
            ExpressionAttributeNames: { ...listingNames, '#updated': 'updatedAt' },
            ExpressionAttributeValues: { ...snapshot.ExpressionAttributeValues, ':remaining': stock - quantity, ':updated': values[':updated'] },
          } });
        } else {
          items.push({ ConditionCheck: snapshot });
        }
      }
      // Conditional races are retried by the existing settlement worker with a fresh read.
      await send(new TransactWriteCommand({ TransactItems: items }));
      return available;
    },
  };
}
