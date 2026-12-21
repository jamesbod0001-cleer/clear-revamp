import { createHash, randomUUID } from 'node:crypto';
import { commerceRequest, commerceTurn, type CommerceDeps } from '../shared/wa-bot/commerce-assistant';
import { publicSeller, sellerMayAcceptOrders } from '../shared/public-seller';
import { cleanUserText } from '../shared/product-requests';
import type { Store, Row, Key, Change } from './store';
import { OFFER, REMINDER, type Binding, type Meta, type Kind } from './meta';

const hash=(s:string)=>createHash('sha256').update(s).digest('hex');
const ID=/^[a-zA-Z0-9_-]{1,128}$/, PHONE=/^\+[1-9]\d{7,14}$/, HANDLE=/^[a-z0-9-]{3,24}$/, CODE=/^[A-Z0-9]{4}-[A-Z0-9]{4}(?:-[A-Z0-9]{4})?$/, META_ID=/^\d{1,40}$/;
const valid=(r:RegExp,v:unknown):v is string=>typeof v==='string'&&r.test(v);
const DAY=86400000, HOUR=3600000, MAX_CONTACTS=40, DAILY_SEND_LIMIT=100;
const globalKey={pk:'SYSTEM',sk:'CONTROL'};
const vendor=(owner:string)=>'VENDOR#'+owner;
const key=(owner:string,sk:string)=>({pk:vendor(owner),sk});
const bindingKey=(owner:string)=>key(owner,'BINDING');
const routeKey=(phoneId:string)=>({pk:'ROUTES',sk:phoneId});
const contactKey=(owner:string,phone:string)=>key(owner,'CONTACT#'+hash(phone));
const campaignKey=(owner:string,id:string)=>key(owner,'CAMPAIGN#'+id);
const nowIso=(n:number)=>new Date(n).toISOString();
function requireThat(ok:unknown,code:string): asserts ok {if(!ok)throw new Error(code);}
const safe=(s:unknown,n=100)=>cleanUserText(s,n).replace(/[\u0000-\u001f\u007f]/g,' ').trim();
const change=(k:Key,b:Row|undefined,a:Record<string,any>):Change=>({key:k,before:b,after:{...k,...a}});
const check=(r:Row):Change=>({key:{pk:r.pk,sk:r.sk},before:r,check:true});
const publicCampaign=(r:Row)=>({id:r.id,kind:r.kind,status:r.status,listingId:r.listingId,dealCode:r.dealCode,dueAt:r.dueAt,createdAt:r.createdAt,approvedAt:r.approvedAt,sellerApprovedAt:r.sellerApprovedAt,recipientCount:r.recipientCount,preview:r.preview});
const publicBinding=(r:Row|undefined)=>r?{status:r.status,handle:r.handle,phoneId:r.phoneId,accountId:r.accountId,displayPhone:r.displayPhone}:null;
const live=(r:Row|undefined):r is Row & Binding=>!!r&&r.status==='ACTIVE';
const totals=(rows:any[])=>rows.reduce((v,r)=>{if(typeof r.amount==='number'&&r.currency==='NGN'&&r.amount>0&&Number.isSafeInteger(Math.round(r.amount*100)))return v+Math.round(r.amount*100);return v;},0)/100;
export type Message={id:string;accountId:string;phoneId:string;address:string;text:string;at:string;audio?:{provider:'meta';mediaId:string;mime?:string}};
export type Receipt={id:string;providerId:string;phoneId:string;address:string;status:string;at:string};
export class VendorService {
  constructor(private db:Store,private data:any,private meta:Meta,private base:string,private clock=()=>Date.now(),private central='',private rank?:CommerceDeps['rank']){}
  private now(){return this.clock();}
  private async get(model:string,id:string) {
    const r=await this.data.models[model].get({id}); if(r.errors?.length)throw new Error('READ_FAILED'); return r.data;
  }
  private async rows(q:(t?:string)=>Promise<any>,max=5) {
    const rows:any[]=[];let t:string|undefined; const tokens=new Set<string>();
    for(let i=0;i<max;i++){const r=await q(t);if(r.errors?.length||!Array.isArray(r.data))throw new Error('READ_FAILED');rows.push(...r.data);if(!r.nextToken)return {rows,partial:false};if(tokens.has(r.nextToken))throw new Error('READ_FAILED');tokens.add(r.nextToken);t=r.nextToken;}
    return {rows,partial:true};
  }
  private async shop(owner:string) {
    const r=await this.rows(t=>this.data.models.Storefront.storefrontByOwner({ownerId:owner},{limit:100,nextToken:t}),1);
    const s=r.rows.length===1&&!r.partial?r.rows[0]:null;
    const u=await this.get('User',owner);
    requireThat(s&&s.ownerId===owner&&s.status==='LIVE'&&HANDLE.test(s.handle)&&sellerMayAcceptOrders(u)&&publicSeller(u)?.verified,'SELLER_NOT_ELIGIBLE');
    return s;
  }
  private async current(b:Row & Binding) {
    const s=await this.shop(b.ownerId);
    requireThat(s.id===b.storefrontId&&s.handle===b.handle&&'+'+String(s.whatsapp??'').replace(/\D/g,'')===b.displayPhone,'BINDING_CHANGED');
    return s;
  }
  private url(route:string){const u=new URL(this.base);requireThat(u.protocol==='https:'&&u.origin===this.base,'WEB_NOT_READY');return new URL(route,u.origin).href;}
  private async agreement(owner:string,code:string) {
    requireThat(valid(CODE,code),'INVALID_CODE');
    const r=await this.rows(t=>this.data.models.Agreement.listAgreementByShortCode({shortCode:code},{limit:100,nextToken:t}),1);
    const a=r.rows.length===1&&!r.partial?r.rows[0]:null;
    requireThat(a&&a.recipientId===owner&&a.shortCode===code&&a.status==='AWAITING_FUNDING'&&ID.test(a.id)&&ID.test(a.senderId),'DEAL_UNAVAILABLE');return a;
  }
  private async buyerPhone(a:any) {
    const buyer=await this.get('User',a.senderId);
    requireThat(buyer?.id===a.senderId&&buyer.isPhoneVerified===true&&PHONE.test(buyer.phoneNumber),'BUYER_NOT_VERIFIED');return buyer.phoneNumber as string;
  }
  private async product(b:Row & Binding,id:string) {
    requireThat(valid(ID,id),'INVALID_ITEM');const l=await this.get('Listing',id);
    requireThat(l&&l.id===id&&l.ownerId===b.ownerId&&l.storefrontId===b.storefrontId&&l.active===true&&(!l.bundleItems?.length)&&(l.stock==null||Number.isInteger(l.stock)&&l.stock>0)&&safe(l.title),'ITEM_UNAVAILABLE');return l;
  }
  async bindingFor(account:string,phone:string) {
    if(!META_ID.test(account)||!META_ID.test(phone)||phone===this.central)return null;
    const route=await this.db.get(routeKey(phone));
    if(!route||route.accountId!==account||!ID.test(route.ownerId))return null;
    const b=await this.db.get(bindingKey(route.ownerId));
    return b&&['ACTIVE','PAUSED'].includes(b.status)&&b.phoneId===phone&&b.accountId===account&&b.ownerId===route.ownerId?b:null;
  }
  private async control(){return this.db.get(globalKey);}
  async seller(owner:string,action:string,p:any={}) {
    requireThat(valid(ID,owner),'INVALID_OWNER');const k=bindingKey(owner),old=await this.db.get(k);
    if(action==='status'){const r=await this.db.list(vendor(owner),'CAMPAIGN#',500);return {binding:publicBinding(old),campaigns:r.rows.map(publicCampaign),partial:r.partial};}
    if(action==='requestConnection') {
      const s=await this.shop(owner);requireThat(!old||old.status==='REQUESTED','CONNECTION_ALREADY_EXISTS');
      requireThat(valid(META_ID,p.accountId)&&valid(META_ID,p.phoneId)&&p.phoneId!==this.central&&valid(PHONE,p.displayPhone),'INVALID_CONNECTION');
      const normalized='+'+String(s.whatsapp??'').replace(/\D/g,'');
      requireThat(normalized===p.displayPhone,'STORE_PHONE_MISMATCH');
      requireThat(await this.db.commit([change(k,old,{ownerId:owner,handle:s.handle,storefrontId:s.id,phoneId:p.phoneId,accountId:p.accountId,displayPhone:p.displayPhone,status:'REQUESTED',requestedAt:nowIso(this.now())})]),'CONFLICT');return {status:'REQUESTED'};
    }
    if(action==='pause') {
      // pausedBy: the seller may switch back on only a pause they made themselves (AVA ON in the Cleer chat).
      requireThat(old,'NO_CONNECTION');requireThat(await this.db.commit([change(k,old,{...old,status:'PAUSED',...(old.status==='ACTIVE'?{pausedBy:'SELLER'}:{})})]),'CONFLICT');return {status:'PAUSED'};
    }
    if(action==='resume') {
      // Only a line Cleer already verified and activated, paused by this seller, with the shop and number unchanged.
      requireThat(old,'NO_CONNECTION');
      if(old.status==='ACTIVE')return {status:'ACTIVE'};
      requireThat(old.status==='PAUSED'&&old.pausedBy==='SELLER'&&old.verifiedAt,'NOT_PAUSED_BY_YOU');
      await this.current(old as Row & Binding);
      const {pausedBy:_p,...rest}=old;
      requireThat(await this.db.commit([change(k,old,{...rest,status:'ACTIVE'})]),'CONFLICT');return {status:'ACTIVE'};
    }
    if(action==='sellerApprove') {
      // The seller's own yes to a drafted post. Cleer staff still approve before anything is queued (operator approve).
      requireThat(valid(ID,p.id),'INVALID_ID');const ck=campaignKey(owner,p.id),r=await this.db.get(ck);
      requireThat(r&&r.status==='DRAFT'&&Date.parse(r.dueAt)>this.now(),'CAMPAIGN_NOT_PENDING');
      if(r.sellerApprovedAt)return {status:'DRAFT',sellerApprovedAt:r.sellerApprovedAt};
      const at=nowIso(this.now());
      requireThat(await this.db.commit([change(ck,r,{...r,sellerApprovedAt:at})]),'CONFLICT');return {status:'DRAFT',sellerApprovedAt:at};
    }
    if(action==='report')return this.report(owner);
    if(action==='campaignMetrics'){requireThat(valid(ID,p.id),'INVALID_ID');return this.metrics(owner,p.id);}
    if(action==='cancel') {
      requireThat(valid(ID,p.id),'INVALID_ID');const ck=campaignKey(owner,p.id),r=await this.db.get(ck);requireThat(r&&['DRAFT','APPROVED'].includes(r.status),'CAMPAIGN_NOT_FOUND');
      requireThat(await this.db.commit([change(ck,r,{...r,status:'CANCELLED',cancelledAt:nowIso(this.now())})]),'CONFLICT');return {status:'CANCELLED'};
    }
    requireThat(live(old),'CONNECTION_NOT_ACTIVE');const b=old as Row & Binding;const shop=await this.current(b);
    if(action==='draft'){
      const kind=p.kind as Kind;requireThat(kind==='OFFER'||kind==='REMINDER','INVALID_KIND');
      const due=Date.parse(p.dueAt);requireThat(Number.isFinite(due)&&due>=this.now()+60000&&due<=this.now()+7*DAY,'INVALID_SCHEDULE');
      // Nigerian quiet hours, 08:00–20:00 WAT.
      requireThat(this.sendHour(due),'QUIET_HOURS');
      let detail:any, params:string[];
      if(kind==='OFFER'){const l=await this.product(b,p.listingId);detail={listingId:l.id};params=[safe(shop.name),safe(l.title),this.url('/s/'+b.handle+'?listing='+encodeURIComponent(l.id))];}
      else {const a=await this.agreement(owner,p.dealCode);await this.buyerPhone(a);detail={dealCode:a.shortCode};params=[safe(shop.name),this.url('/agreements/details/'+a.id)];}
      requireThat(params.every(x=>x&&x.length<=300),'INVALID_TEMPLATE_PARAMS');
      const preview=(kind==='OFFER'?OFFER:REMINDER).replace(/{{(\d)}}/g,(_,i)=>params[Number(i)-1]);
      const id=randomUUID(),ck=campaignKey(owner,id),date=nowIso(this.now()).slice(0,10),dk=key(owner,'DRAFTLIMIT#'+date),limit=await this.db.get(dk);
      requireThat((limit?.count??0)<10,'DAILY_DRAFT_LIMIT');
      requireThat(await this.db.commit([check(b),change(dk,limit,{count:(limit?.count??0)+1,expiresAt:Math.floor((this.now()+2*DAY)/1000)}),change(ck,undefined,{id,kind,...detail,status:'DRAFT',preview,params,dueAt:nowIso(due),createdAt:nowIso(this.now()),expiresAt:Math.floor((due+90*DAY)/1000)})]),'CONFLICT');
      return {id,status:'DRAFT',preview};
    }
    throw new Error('UNKNOWN_ACTION');
  }
  /** Operator calls via authenticated IAM Lambda invocation only. No public or seller route reaches this method. */
  async operator(action:string,p:any={}) {
    requireThat(typeof p.reason==='string'&&p.reason.trim().length>=5&&p.reason.length<=500,'REASON_REQUIRED');
    const audit=(type:string)=>change({pk:'AUDIT',sk:nowIso(this.now())+'#'+randomUUID()},undefined,{type,ownerId:p.ownerId??null,campaignId:p.id??null,reason:p.reason});
    if(action==='switch'){
      requireThat(typeof p.enabled==='boolean','INVALID_SWITCH');const c=await this.control();
      requireThat(await this.db.commit([change(globalKey,c,{enabled:p.enabled,updatedAt:nowIso(this.now())}),audit('SWITCH')]),'CONFLICT');return {enabled:p.enabled};
    }
    if(action==='monitor'){
      const day=nowIso(this.now()).slice(0,10),budget=await this.db.get({pk:'SYSTEM',sk:'DAILY#'+day});
      const due=await this.db.list('QUEUE','DUE#',50,'DUE#'+nowIso(this.now())+'~');
      return {enabled:(await this.control())?.enabled===true,claimedToday:budget?.count??0,claimLimit:DAILY_SEND_LIMIT,dueCount:due.rows.length,partial:due.partial};
    }
    requireThat(valid(ID,p.ownerId),'INVALID_OWNER');const k=bindingKey(p.ownerId),b=await this.db.get(k);requireThat(b,'NO_CONNECTION');
    if(action==='inspect'){const r=await this.db.list(vendor(p.ownerId),'CAMPAIGN#',500);return {binding:publicBinding(b),campaigns:r.rows.map(publicCampaign),partial:r.partial};}
    if(action==='activate'){
      requireThat(['REQUESTED','PAUSED'].includes(b.status),'INVALID_STATE');await this.current(b as Row & Binding);
      const s=await this.shop(p.ownerId),actual=await this.meta.verifyNumber(b.accountId,b.phoneId);
      requireThat(actual===b.displayPhone&&actual==='+'+String(s.whatsapp??'').replace(/\D/g,'')&&b.phoneId!==this.central,'PHONE_NOT_VERIFIED');
      const rk=routeKey(b.phoneId),route=await this.db.get(rk);
      requireThat(!route||route.ownerId===p.ownerId&&route.accountId===b.accountId,'PHONE_ALREADY_BOUND');
      requireThat(await this.db.commit([change(k,b,{...b,status:'ACTIVE',verifiedAt:nowIso(this.now())}),change(rk,route,{ownerId:p.ownerId,accountId:b.accountId}),audit('ACTIVATE')]),'CONFLICT');return {status:'ACTIVE'};
    }
    if(action==='pause'){requireThat(await this.db.commit([change(k,b,{...b,status:'PAUSED',pausedBy:'CLEER'}),audit('PAUSE')]),'CONFLICT');return {status:'PAUSED'};}
    if(action==='approve'){
      requireThat(live(b)&&valid(ID,p.id),'INVALID_CAMPAIGN');const shop=await this.current(b as Row & Binding);
      const ck=campaignKey(p.ownerId,p.id),c=await this.db.get(ck);requireThat(c?.status==='DRAFT'&&Date.parse(c.dueAt)>this.now(),'CAMPAIGN_NOT_PENDING');
      const kind=c.kind as Kind;await this.meta.verifyTemplate(b.accountId,kind);
      let contacts:Row[];
      if(kind==='OFFER'){
        const l=await this.product(b as Row & Binding,c.listingId);
        requireThat(JSON.stringify(c.params)===JSON.stringify([safe(shop.name),safe(l.title),this.url('/s/'+b.handle+'?listing='+encodeURIComponent(l.id))]),'DRAFT_CHANGED');
        const all=await this.db.list(vendor(p.ownerId),'CONTACT#',500);
        // Never silently target only a partial audience; cap this pilot to 40 consenting recipients.
        requireThat(!all.partial,'AUDIENCE_TOO_LARGE');contacts=all.rows.filter(r=>r.offer===true&&PHONE.test(r.phone)&&r.offerAt>=this.now()-90*DAY);
        requireThat(contacts.length<=MAX_CONTACTS,'AUDIENCE_TOO_LARGE');
      }else{
        const a=await this.agreement(p.ownerId,c.dealCode),phone=await this.buyerPhone(a);
        requireThat(JSON.stringify(c.params)===JSON.stringify([safe(shop.name),this.url('/agreements/details/'+a.id)]),'DRAFT_CHANGED');const contact=await this.db.get(contactKey(p.ownerId,phone));
        contacts=contact&&contact.reminderCode===a.shortCode&&contact.reminderAt>=this.now()-7*DAY?[contact]:[];
      }
      requireThat(contacts.length>0,'NO_CONSENTED_RECIPIENTS');
      const writes:Change[]=[check(b),change(ck,c,{...c,status:'APPROVED',approvedAt:nowIso(this.now()),recipientCount:contacts.length}),audit('APPROVE')];
      for(const contact of contacts){
        const id=hash(p.ownerId+'|'+c.id+'|'+contact.sk);
        const jk=key(p.ownerId,'JOB#'+c.id+'#'+id),qk={pk:'QUEUE',sk:'DUE#'+c.dueAt+'#'+id};
        // Store one immutable approval snapshot and one indexed queue record per recipient.
        writes.push(change(jk,undefined,{id,campaignId:c.id,consentKey:contact.sk,consentAt:kind==='OFFER'?contact.offerAt:contact.reminderAt,kind,status:'QUEUED',dueAt:c.dueAt,expiresAt:c.expiresAt}),
          change(qk,undefined,{ownerId:p.ownerId,jobId:id,campaignId:c.id,expiresAt:c.expiresAt}));
      }
      requireThat(await this.db.commit(writes),'CONFLICT');return {status:'APPROVED',recipientCount:contacts.length};
    }
    if(action==='campaignMetrics'){
      requireThat(valid(ID,p.id),'INVALID_ID');return this.metrics(p.ownerId,p.id);
    }
    throw new Error('UNKNOWN_OPERATION');
  }
  private sendHour(t:number){const h=new Date(t+HOUR).getUTCHours();return h>=8&&h<20;}
  private async metrics(owner:string,id:string){
    const c=await this.db.get(campaignKey(owner,id));requireThat(c,'CAMPAIGN_NOT_FOUND');
    const jobs=await this.db.list(vendor(owner),'JOB#'+id+'#',MAX_CONTACTS+1);
    const counts:Record<string,number>={};for(const j of jobs.rows.filter(j=>j.campaignId===id))counts[j.status]=(counts[j.status]??0)+1;
    return {campaign:publicCampaign(c),counts,partial:jobs.partial};
  }
  async report(owner:string) {
    const now=this.now(),date=new Date(now+HOUR),end=Date.UTC(date.getUTCFullYear(),date.getUTCMonth(),date.getUTCDate()+1)-HOUR, start=end-56*DAY;
    const r=await this.rows(t=>this.data.models.Agreement.agreementsBySellerAndDate({recipientId:owner,createdAt:{between:[nowIso(start),nowIso(end)]}},{limit:100,nextToken:t}));
    const rows=[...new Map(r.rows.filter(a=>a.recipientId===owner&&a.createdAt>=nowIso(start)&&a.createdAt<nowIso(end)&&a.status!=='DRAFT').map(a=>[a.id,a])).values()];
    const periods=[0,1,2,3,4,5,6,7].map(i=>{
      const from=start+i*7*DAY,to=from+7*DAY,cohort=rows.filter(a=>a.createdAt>=nowIso(from)&&a.createdAt<nowIso(to));
      const funded=cohort.filter(a=>a.fundedAt&&Date.parse(a.fundedAt)<=now||['FUNDED','IN_PROGRESS','READY_FOR_RELEASE','PROCESSING_RELEASE','RELEASED','DISPUTED'].includes(a.status));
      const released=cohort.filter(a=>a.status==='RELEASED');
      return {from:nowIso(from),to:nowIso(to),deals:cohort.length,funded:funded.length,released:released.length,conversion:cohort.length?funded.length/cohort.length:null,releasedDealValue:totals(released)};
    });
    const last=periods.slice(-4),forecast=r.partial||last.some(p=>p.deals===0)?null:last.reduce((n,p)=>n+p.funded,0)/4;
    const contacts=await this.db.list(vendor(owner),'CONTACT#',500);
    return {periods,partial:r.partial,leadActivity:{distinctPhoneHashes:contacts.rows.length,optedInOffers:contacts.rows.filter(c=>c.offer===true&&c.offerAt>=now-90*DAY).length,requestedReminders:contacts.rows.filter(c=>c.reminderCode&&c.reminderAt>=now-7*DAY).length,pausedForHuman:contacts.rows.filter(c=>c.handoff).length,partial:contacts.partial},forecastNext7DaysFundedDeals:forecast,forecastMethod:'Mean of latest four seven-day cohorts; not a guarantee. No forecast when incomplete or sparse.',valueDefinition:'Gross NGN released deal face value by deal creation cohort, not seller revenue, profit or bank settlement.',conversionDefinition:'Share of created deals recorded as funded (not web visit conversion). Recent cohorts may mature later.'};
  }
  async inbound(m:Message) {
    const b=await this.bindingFor(m.accountId,m.phoneId);
    if(!b||!PHONE.test(m.address)||typeof m.id!=='string'||!m.id.startsWith('wamid.'))return;
    const at=Date.parse(m.at),now=this.now();if(!Number.isFinite(at)||at>now+60000||at<now-DAY)return;
    const text=m.text.trim(),stop=/^(stop|unsubscribe|cancel offers|stop offers|stop reminders|opt out)[.!]?$/i.test(text);
    const ckey=contactKey(b.ownerId,m.address),seen=key(b.ownerId,'IN#'+hash(m.id));
    if(await this.db.get(seen))return;
    const control=await this.control(),active=live(b)&&control?.enabled===true;
    if(!active&&!stop)return;
    let c=await this.db.get(ckey);
    if(c&&!stop&&at<(c.eventAt??0))return; // STOP is conservatively honored even if delivered out of order
    const next:Record<string,any>={...c,phone:m.address,eventAt:Math.max(at,c?.eventAt??0),lastInboundAt:Math.max(at,c?.lastInboundAt??0)};
    const hour=Math.floor(now/HOUR),count=c?.hour===hour?Number(c.hourCount??0):0;
    if(!stop&&count>=30)return;
    Object.assign(next,{hour,hourCount:count+1});
    let response:string|null=null;
    const remind=/^REMIND ME ([A-Z0-9-]+)$/i.exec(text);
    if(stop){
      Object.assign(next,{offer:false,offerAt:0,reminderCode:null,reminderAt:0,stoppedAt:Math.max(at,c?.stoppedAt??0,c?.offerAt??0,c?.reminderAt??0),phone:undefined});
      response='You are unsubscribed from automated promotions and reminders. To opt in again, send START OFFERS or request a new reminder.';
    }else if(/^START OFFERS[.!]?$/i.test(text)){
      // Equal-timestamp events never override a STOP. Re-enrol only on a later explicit message.
      if((c?.stoppedAt??0)>=at)return;
      await this.current(b as Row & Binding);
      Object.assign(next,{offer:true,offerAt:at,phone:m.address});
      response='You opted in to product offers from this seller (at most one per week). Reply STOP at any time.';
    }else if(remind){
      if((c?.stoppedAt??0)>=at)return;
      try{
        const a=await this.agreement(b.ownerId,remind[1].toUpperCase());
        if(await this.buyerPhone(a)!==m.address)throw new Error('DEAL_UNAVAILABLE');
        Object.assign(next,{reminderCode:a.shortCode,reminderAt:at});
        response='You requested one reminder for your unpaid Cleer deal. Reply STOP to cancel. Payment is verified only in Cleer.';
      }catch{response='That reminder is unavailable. Check your deal in Cleer and ensure your phone is verified.';}
    }else if(/^AGENT$/i.test(text)){
      Object.assign(next,{handoff:true,handoffAt:at});response='Automated chat paused. Please contact this seller directly or open Cleer for transaction support. Send MENU to resume the assistant.';
    }else if(c?.handoff&&!/^MENU$/i.test(text)) {
      response=null;
    }else{
      if(/^MENU$/i.test(text))Object.assign(next,{handoff:false});
      if(text==='[VOICE_UNAVAILABLE]') { response='I couldn’t reliably hear that voice note. Please type the product or budget. Never send OTP, BVN or card details.'; }
      else if(!/^MENU$|^hi$|^hello$/i.test(text)){
        const r=await this.current(b as Row & Binding);
        // Interpret all free text as a query inside the registered store, never honor cross-shop or private commands.
        const q=/^(delivery|returns|hours)[?.!]*$/i.test(text)?text.replace(/[?.!]+$/,'') : text.replace(/^(product|products|i need|i want|show me)\s+/i,'');
        const req=commerceRequest('SHOP '+r.handle+' '+q.slice(0,180),null);
        if(req?.kind==='shop')response=(await commerceTurn(req,null,{client:this.data,base:this.base,now:this.clock,rank:this.rank})).text;
      }else{
        response='Welcome to '+b.handle+'. Ask for a product or budget, DELIVERY, RETURNS or HOURS. START OFFERS opts in to seller promotions. REMIND ME <deal code> requests one unpaid-deal reminder. STOP opts out. AGENT pauses this bot.';
      }
    }
    // Never keep a message body, name or raw customer data in an audit log. Store only explicit opt-in and operational metadata.
    if(!next.offer&&!next.reminderCode)next.phone=undefined;
    // Keep opt-out evidence longer; ordinary non-consenting lead metadata expires after 30 days.
    next.expiresAt=Math.floor((now+(next.stoppedAt?365:next.offer||next.reminderCode?180:30)*DAY)/1000);
    const replyId='waout_'+hash(b.ownerId+'|in|'+m.id);
    const outbound=key(b.ownerId,'REPLY#'+replyId);
    const writes:Change[]=[change(ckey,c,next),change(seen,undefined,{expiresAt:Math.floor((now+2*DAY)/1000)})];
    // Record the reply claim atomically with deduplication, including opt-out. If a send is ambiguous never automatically retry.
    if(response&&active&&at+DAY-30000>now){writes.push(check(b),check(control!),change(outbound,undefined,{status:'CLAIMED',expiresAt:Math.floor((now+7*DAY)/1000)}));}
    if(!await this.db.commit(writes))throw new Error('RETRY_INBOUND');
    if(!response||!active||at+DAY-30000<=now)return;
    let providerId:string|undefined;
    try{providerId=await this.meta.send(b as Row & Binding,m.address,replyId,{text:response});}catch{console.warn('VENDOR_AI_REPLY_UNCONFIRMED');}
    const claim=await this.db.get(outbound);
    if(claim)await this.db.commit([change(outbound,claim,{...claim,status:providerId?'ACCEPTED':'UNKNOWN',providerId})]);
  }
  async sweep() {
    const now=this.now(); if(!this.sendHour(now)||(await this.control())?.enabled!==true)return {claimed:0};
    const due=await this.db.list('QUEUE','DUE#',10,'DUE#'+nowIso(now)+'~');
    let claimed=0;
    for(const q of due.rows)try{if(await this.process(q))claimed++;}catch{console.error('VENDOR_AI_JOB_REVIEW_REQUIRED');}
    return {claimed,partial:due.partial};
  }
  private async process(q:Row) {
    const owner=q.ownerId,jk=key(owner,'JOB#'+q.campaignId+'#'+q.jobId),j=await this.db.get(jk);
    const c=j&&await this.db.get(campaignKey(owner,j.campaignId)),b=await this.db.get(bindingKey(owner)),control=await this.control();
    if(!j||j.status!=='QUEUED'){await this.db.commit([{key:q,before:q}]);return false;}
    const contact=await this.db.get(key(owner,j.consentKey));
    const finish=async(status:string)=>this.db.commit([{key:q,before:q},change(jk,j,{...j,status,finishedAt:nowIso(this.now())})]);
    const n=this.now();
    if(control?.enabled!==true||!this.sendHour(n))return false;
    if(!live(b)||!c||c.status!=='APPROVED'||!contact||contact.handoff||!PHONE.test(contact.phone)||n>Date.parse(c.dueAt)+DAY){await finish('SKIPPED');return false;}
    const offer=j.kind==='OFFER';
    if(offer?(!contact.offer||contact.offerAt!==j.consentAt||contact.offerAt<n-90*DAY||Number(contact.lastOfferAt??0)>n-7*DAY):
      (contact.reminderCode!==c.dealCode||contact.reminderAt!==j.consentAt||contact.reminderAt<n-7*DAY)){await finish('SKIPPED');return false;}
    let params:string[];
    try{
      const s=await this.current(b);
      if(offer){const l=await this.product(b,c.listingId);params=[safe(s.name),safe(l.title),this.url('/s/'+b.handle+'?listing='+encodeURIComponent(l.id))];}
      else {const a=await this.agreement(owner,c.dealCode);requireThat(await this.buyerPhone(a)===contact.phone,'BUYER_CHANGED');params=[safe(s.name),this.url('/agreements/details/'+a.id)];}
      requireThat(params.every(x=>x&&x.length<=300)&&JSON.stringify(params)===JSON.stringify(c.params),'DRAFT_CHANGED');
      await this.meta.verifyTemplate(b.accountId,j.kind);
    }catch{await finish('SKIPPED_REVIEW');return false;}
    const today=nowIso(n).slice(0,10),dk={pk:'SYSTEM',sk:'DAILY#'+today},d=await this.db.get(dk);
    if((d?.count??0)>=DAILY_SEND_LIMIT)return false;
    const cb='waout_'+j.id,receiptKey={pk:'RECEIPTS',sk:cb};
    // Atomically check the latest consent, operator switch, seller status, campaign status, global daily cap, and queue claim.
    // A STOP/cancellation that commits before this claim blocks the send. In-flight provider calls cannot be recalled.
    if(!await this.db.commit([check(b),check(c),check(control),change(dk,d,{count:(d?.count??0)+1,expiresAt:Math.floor((n+90*DAY)/1000)}),
      change(key(owner,j.consentKey),contact,{...contact,...(offer?{lastOfferAt:n}:{reminderCode:null,reminderAt:0}),...(!offer&&!contact.offer?{phone:undefined}:{})}),
      change(jk,j,{...j,status:'CLAIMED',claimedAt:nowIso(n)}),{key:q,before:q},change(receiptKey,undefined,{ownerId:owner,campaignId:c.id,jobId:j.id,recipientHash:hash(contact.phone),phoneId:b.phoneId,accountId:b.accountId,expiresAt:j.expiresAt})]))return false;
    let providerId:string|undefined;
    try{providerId=await this.meta.send(b,contact.phone,cb,{kind:j.kind,params});}catch{console.warn('VENDOR_AI_SEND_UNCONFIRMED');}
    const claimed=await this.db.get(jk);
    if(claimed?.status==='CLAIMED')await this.db.commit([change(jk,claimed,{...claimed,status:providerId?'ACCEPTED':'UNKNOWN',providerId,finishedAt:nowIso(this.now())})]);
    return true;
  }
  async receipt(accountId:string,r:Receipt){
    const p=await this.db.get({pk:'RECEIPTS',sk:r.id});
    if(!p||p.accountId!==accountId||p.phoneId!==r.phoneId||p.recipientHash!==hash(r.address))return;
    const jk=key(p.ownerId,'JOB#'+p.campaignId+'#'+p.jobId),j=await this.db.get(jk);
    if(!j||j.providerId&&j.providerId!==r.providerId)return;
    const ranks:Record<string,number>={CLAIMED:0,UNKNOWN:0,ACCEPTED:1,SENT:2,FAILED:3,DELIVERED:4,READ:5};
    if(!Object.hasOwn(ranks,r.status)||!Object.hasOwn(ranks,j.status)||ranks[r.status]<=ranks[j.status])return;
    if(!await this.db.commit([change(jk,j,{...j,status:r.status,providerId:r.providerId,receiptAt:r.at})]))throw new Error('RETRY_RECEIPT');
  }
}
