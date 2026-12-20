import { createHash } from 'node:crypto';
import { fail } from './auth.utils';
type Source='LINK'|'LISTING'|'GUEST';
/** Stable, scoped ID for one explicit checkout attempt. Older clients may omit the nonce.
 * A retry reopens the originally committed deal, even if the quote or link changed after commit.
 * This never creates or authorizes a payment. */
export function checkoutRequestId(owner:string,source:Source,resource:string,nonce:unknown) {
  if(nonce==null)return undefined;
  if(typeof nonce!=='string'||!(/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(nonce)))fail('INVALID_REQUEST','Refresh the checkout and try again.');
  return 'checkout-'+createHash('sha256').update(JSON.stringify([owner,source,resource,nonce.toLowerCase()])).digest('hex');
}
export async function existingCheckout(client:any,id:string|undefined,owner:string,source:Source,resource:string) {
  if(!id)return null;
  const r=await client.models.Agreement.get({id});
  if(r.errors?.length)fail('CHECKOUT_UNAVAILABLE','Could not check your checkout. Try again using the same request.');
  const a=r.data;
  if(!a)return null;
  if(a.id!==id||a.senderId!==owner||a.initiatorId!==owner||a.status==='DRAFT'||(source==='LISTING'?a.storefrontListingId!==resource:a.paymentLinkId!==resource))fail('CHECKOUT_UNAVAILABLE','Could not resume that checkout.');
  return a;
}
