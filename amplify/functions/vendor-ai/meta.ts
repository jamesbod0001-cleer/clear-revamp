import { verifyWhatsAppSignature, whatsappChallenge, parseWhatsAppEvents } from '../shared/whatsapp-support';
export { verifyWhatsAppSignature, whatsappChallenge, parseWhatsAppEvents };
export const OFFER = 'New from {{1}}: {{2}}. View the seller page: {{3}}. Reply STOP to stop offers.';
export const REMINDER = 'You requested a reminder from {{1}}. Review your Cleer deal: {{2}}. Reply STOP to stop reminders.';
export type Kind = 'OFFER'|'REMINDER';
export const template = (kind:Kind) => kind==='OFFER' ? 'cleer_vendor_offer_v1' : 'cleer_vendor_reminder_v1';
export type Binding = { phoneId:string; accountId:string; ownerId:string; handle:string; storefrontId:string; displayPhone:string };
export interface Meta {
  verifyNumber(account:string, phone:string):Promise<string>;
  verifyTemplate(account:string, kind:Kind):Promise<void>;
  send(binding:Binding, to:string, callback:string, body:{text:string}|{kind:Kind;params:string[]}):Promise<string>;
}
export class GraphMeta implements Meta {
  constructor(private env=process.env, private request:typeof fetch=fetch) {}
  private async call(path:string, query:Record<string,string>={}, body?:any) {
    const version=this.env.VENDOR_AI_GRAPH_VERSION, token=this.env.VENDOR_AI_ACCESS_TOKEN;
    if(!/^v\d{1,3}\.0$/.test(version ?? '') || !token || /\s/.test(token) || !/^\d{1,40}(?:\/(?:phone_numbers|message_templates|messages))?$/.test(path)) throw new Error('META_NOT_READY');
    const url=new URL('https://graph.facebook.com/'+version+'/'+path);
    for(const [k,v] of Object.entries(query)) url.searchParams.set(k,v);
    const r=await this.request(url,{method:body?'POST':'GET',redirect:'error',signal:AbortSignal.timeout(8000),
      headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},...(body?{body:JSON.stringify(body)}:{})});
    if(!r.ok) throw new Error('META_UNCONFIRMED');
    const result=await r.json(); if(result?.error) throw new Error('META_UNCONFIRMED'); return result;
  }
  async verifyNumber(account:string, phone:string) {
    const r=await this.call(account+'/phone_numbers',{fields:'id,display_phone_number',limit:'100'});
    const row=r.data?.find((p:any)=>p.id===phone);
    const display=String(row?.display_phone_number??'').replace(/\D/g,'');
    if(!/^[1-9]\d{7,14}$/.test(display)) throw new Error('PHONE_NOT_VERIFIED');
    return '+'+display;
  }
  async verifyTemplate(account:string,kind:Kind) {
    const r=await this.call(account+'/message_templates',{name:template(kind),fields:'name,status,category,language,components',limit:'100'});
    const matching=r.data?.filter((t:any)=>t.name===template(kind)&&t.language==='en_US'&&t.status==='APPROVED'
      &&t.category===(kind==='OFFER'?'MARKETING':'UTILITY')&&Array.isArray(t.components)&&t.components.length===1
      &&t.components[0].type==='BODY'&&t.components[0].text===(kind==='OFFER'?OFFER:REMINDER));
    if(matching?.length!==1) throw new Error('TEMPLATE_NOT_APPROVED');
  }
  async send(b:Binding,to:string,callback:string,body:{text:string}|{kind:Kind;params:string[]}) {
    if(!/^\+[1-9]\d{7,14}$/.test(to)||!/^waout_[a-f0-9]{64}$/.test(callback)) throw new Error('INVALID_RECIPIENT');
    if('text' in body && (!body.text.trim()||body.text.length>4096)) throw new Error('INVALID_MESSAGE');
    const content='text' in body ? {type:'text',text:{body:body.text,preview_url:false}} :
      {type:'template',template:{name:template(body.kind),language:{code:'en_US'},components:[{type:'body',parameters:body.params.map(text=>({type:'text',text}))}]}};
    const r=await this.call(b.phoneId+'/messages',{}, {messaging_product:'whatsapp',recipient_type:'individual',to:to.slice(1),biz_opaque_callback_data:callback,...content});
    const id=r.messages?.[0]?.id;
    if(r.messaging_product!=='whatsapp'||typeof id!=='string'||!id.startsWith('wamid.')) throw new Error('META_UNCONFIRMED');
    return id as string;
  }
}
