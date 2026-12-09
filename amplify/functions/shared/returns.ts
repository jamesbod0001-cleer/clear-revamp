/**
 * Edge-Del-Return, with the money rule decided for Nigeria (as on the big marketplaces: free returns for a wrong or
 * faulty item, the buyer pays when it was their choice). Cleer never pays the return courier.
 *  - The seller agreed to refund a problem the buyer reported (wrong, faulty, not as described, damaged): the seller pays
 *    the return courier, before it is booked. If they don't pay within RULES.returns.sellerPayMs, the buyer keeps the
 *    item and is refunded.
 *  - The buyer asked to cancel and the seller agreed: the buyer pays it, from what is refunded to them.
 * The held money goes back to the buyer when the seller confirms the item is back, or the courier's delivery scan does.
 * The seller can also let the buyer keep the item: the refund then goes out at once.
 */
export type ReturnPayer = 'SELLER' | 'BUYER';

export function returnPayer(a: { senderId?: string | null; cancelRequestedById?: string | null }, agreedCancel: boolean): ReturnPayer {
  return agreedCancel && !!a.senderId && a.cancelRequestedById === a.senderId ? 'BUYER' : 'SELLER';
}

export function returnCaseAction(payer: ReturnPayer, hours: number) {
  return payer === 'SELLER'
    ? `The seller pays the return courier (a wrong or faulty item). Ask them to pay for it before booking. If they haven't within ${hours} hours, let the buyer keep the item and refund them. Refund the buyer from the held money when the item is back (seller confirms, or the courier's delivery scan).`
    : `The buyer pays the return courier (they asked to cancel): record it as a "Return to sender" courier charge so it comes out of their refund. Refund the rest from the held money when the item is back (seller confirms, or the courier's delivery scan).`;
}
