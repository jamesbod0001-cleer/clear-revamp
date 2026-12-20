import { createHash } from 'node:crypto';
import type { Message, Receipt } from './service';
import type { Store, Key } from './store';
export type InboxEvent = { kind:'message'; message:Message; owner:string } | { kind:'receipt'; account:string; receipt:Receipt; owner:string };
const hash=(s:string)=>createHash('sha256').update(s).digest('hex');
export const stopMessage=(text:string)=>/^(stop|unsubscribe|cancel offers|stop offers|stop reminders|opt out)[.!]?$/i.test(text.trim());
export function inboxKey(e:InboxEvent):Key {
  const m=e.kind==='message'?e.message:e.receipt;
  const account=e.kind==='message'?e.message.accountId:e.account;
  return {pk:'INBOX#'+hash(JSON.stringify([account,m.phoneId,m.address])),sk:'EVENT#'+hash(JSON.stringify(e.kind==='message'?[e.owner,m.id]:[e.owner,m.id,e.receipt.providerId,e.receipt.status,e.receipt.at]))};
}
/** Acknowledge only after durable conditional intake; duplicate callbacks never create another job. */
export async function enqueue(store:Store,e:InboxEvent,now=Date.now()){
  const key=inboxKey(e);
  if(await store.get(key))return;
  if(!await store.commit([{key,after:{...key,event:e,expiresAt:Math.floor(now/1000)+86400}}])&&!await store.get(key)) throw Error('INBOX_RETRY');
}
/** Stream replays read the current row, not the raw stream image, and remove the body after delivery. */
export async function consume(store:Store,key:Key,process:(e:InboxEvent)=>Promise<void>){
  if(!/^INBOX#[a-f0-9]{64}$/.test(key.pk)||!/^EVENT#[a-f0-9]{64}$/.test(key.sk))throw Error('INVALID_INBOX_KEY');
  const row=await store.get(key);
  if(!row?.event)return;
  const e=row.event as InboxEvent;
  if(e.kind!=='message'&&e.kind!=='receipt')throw Error('INVALID_INBOX_EVENT');
  const expected=inboxKey(e);
  if(expected.pk!==key.pk||expected.sk!==key.sk)throw Error('INVALID_INBOX_EVENT');
  await process(e);
  if(!await store.commit([{key,before:row,after:{...key,done:true,expiresAt:row.expiresAt}}])){
    if((await store.get(key))?.event)throw Error('INBOX_RETRY');
  }
}
