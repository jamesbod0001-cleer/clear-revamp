import { randomBytes } from 'node:crypto';
import { sha256, appendDeliveryEvent } from './proof-chain';
import { fail } from './auth.utils';

export async function riderWebAction(client: any, input: any, apply: (s: any, op: string, arg: string, source: string) => Promise<string>) {
  if (!/^[A-Za-z0-9_-]{43}$/.test(input.riderToken ?? '')) fail('INVALID_LINK');
  const access = await client.models.RiderAccess.get({ id: sha256(input.riderToken) });
  const link = access.data;
  if (access.errors?.length || !link || !Number.isFinite(Date.parse(link.expiresAt)) || Date.parse(link.expiresAt) <= Date.now()) fail('LINK_EXPIRED');
  const { data: s } = await client.models.Shipment.get({ id: link.shipmentId });
  if (!s || s.method !== 'RIDER' || s.riderPhone !== link.phone) fail('LINK_EXPIRED');
  const { data: agreement } = await client.models.Agreement.get({ id: s.agreementId });
  if (!agreement || agreement.activeShipmentId !== s.id) fail('NOT_ACTIVE');
  const canAct = ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY', 'ISSUE'].includes(s.status) && ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(agreement.status);
  if (input.action === 'get') return { ref: s.riderRef, status: s.status, agreementStatus: agreement.status, canAct };
  if (!canAct) fail('NOT_ACTIVE');
  if (input.action === 'location') {
    const { lat, lng, accuracyM } = input;
    if (typeof lat !== 'number' || typeof lng !== 'number' || !Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180 || (accuracyM != null && (typeof accuracyM !== 'number' || !Number.isFinite(accuracyM) || accuracyM < 0 || accuracyM > 5000))) fail('INVALID_LOCATION');
    if (link.lastLocationAt && Date.now() - Date.parse(link.lastLocationAt) < 10_000) return { ok: true, message: 'Location already up to date.' };
    const at = new Date().toISOString();
    const claim = await client.graphql({ query: `mutation RiderLocation($input: UpdateRiderAccessInput!, $condition: ModelRiderAccessConditionInput) { updateRiderAccess(input: $input, condition: $condition) { id } }`, variables: {
      input: { id: link.id, lastLocationAt: at }, condition: link.lastLocationAt ? { lastLocationAt: { eq: link.lastLocationAt } } : { lastLocationAt: { attributeExists: false } },
    } });
    if (claim.errors?.length) fail('TRY_AGAIN');
    await appendDeliveryEvent(client, s, { type: 'LOCATION', source: 'RIDER_WEB', actorId: `RIDER:${link.phone}`, lat, lng, accuracyM, occurredAt: at });
    return { ok: true, message: 'Location shared.' };
  }
  const op = ({ pickup: '1', onway: '2', delivered: '3', problem: '4' } as Record<string, string>)[input.action];
  if (!op) fail('UNKNOWN_ACTION');
  if (op === '1' && s.status !== 'BOOKED') fail('INVALID_STEP');
  if (op === '2' && !['PICKED_UP', 'IN_TRANSIT'].includes(s.status)) fail('INVALID_STEP');
  if (op === '3' && !['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'].includes(s.status)) fail('INVALID_STEP');
  const arg = String(op === '3' ? input.code ?? '' : input.note ?? '').trim().slice(0, 500);
  if (op === '3' && !/^\d{6}$/.test(arg)) fail('CODE_REQUIRED');
  if (op === '4' && arg.length < 5) fail('NOTE_REQUIRED');
  return { ok: true, message: await apply(s, op, arg, 'RIDER_WEB') };
}

export function riderWebPage() {
  const nonce = randomBytes(16).toString('base64');
  return { statusCode: 200, headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer',
    'Content-Security-Policy': `default-src 'none'; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'` },
    body: `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Cleer delivery</title><style nonce="${nonce}">body{font:16px system-ui;max-width:440px;margin:32px auto;padding:20px;color:#030551}button,input{font:inherit;padding:14px;margin:8px 0;width:100%;box-sizing:border-box}button{background:#60e491;border:0;border-radius:10px}p{line-height:1.5}</style></head><body><h1>Cleer delivery</h1><p id="status" role="status">Checking your delivery…</p><p id="message" role="status"></p><p>Only enter the buyer’s handover code after they have inspected the item. Sharing your location is optional and stops when you close or hide this page.</p><button id="pickup">Picked up</button><button id="onway">On the way</button><input id="code" inputmode="numeric" maxlength="6" placeholder="Buyer’s 6-digit code" aria-label="Buyer’s handover code"><button id="delivered">Confirm delivery</button><input id="note" maxlength="500" placeholder="Describe a problem" aria-label="Describe a problem"><button id="problem">Report problem</button><button id="location">Share location</button><button id="stop" hidden>Stop sharing</button><script nonce="${nonce}">
const token=location.hash.slice(1);history.replaceState(null,'',location.pathname);const status=document.getElementById('status'),message=document.getElementById('message');let busy=false,watch=null,last=0,current=null;
function controls(){for(const action of ['pickup','onway','delivered','problem','location']){let allowed=current&&current.canAct;if(action==='pickup')allowed=allowed&&current.status==='BOOKED';if(action==='onway'||action==='delivered')allowed=allowed&&['PICKED_UP','IN_TRANSIT','OUT_FOR_DELIVERY'].includes(current.status);document.getElementById(action).disabled=busy||!allowed;}}
async function send(action,extra={}){if(busy)return;busy=true;controls();try{const r=await fetch(location.pathname,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({riderToken:token,action,...extra})});const d=await r.json();if(!r.ok)throw new Error(d.message||'Request failed');if(action==='get'){current=d;status.textContent='Delivery '+d.ref+' · '+d.status.replaceAll('_',' ')+(d.canAct?'':' · Updates closed ('+d.agreementStatus.replaceAll('_',' ')+')');if(!d.canAct)stop();}else message.textContent=d.message||'Update recorded';return d;}catch(e){message.textContent=e.message;if(action==='get'){current=null;stop();}}finally{busy=false;controls();if(action!=='get'&&action!=='location')send('get');}}
for(const action of ['pickup','onway','delivered','problem'])document.getElementById(action).onclick=()=>send(action,{code:document.getElementById('code').value,note:document.getElementById('note').value});
function stop(){if(watch!==null)navigator.geolocation.clearWatch(watch);watch=null;document.getElementById('stop').hidden=true;}document.getElementById('stop').onclick=stop;
document.addEventListener('visibilitychange',()=>{if(document.hidden)stop();else send('get');});
document.getElementById('location').onclick=()=>{if(!navigator.geolocation){message.textContent='Location is not available on this device.';return;}if(watch!==null)return;watch=navigator.geolocation.watchPosition(p=>{if(Date.now()-last<15000||busy)return;last=Date.now();send('location',{lat:p.coords.latitude,lng:p.coords.longitude,accuracyM:p.coords.accuracy});},()=>{message.textContent='Location permission was not granted.';stop();},{enableHighAccuracy:true,maximumAge:10000});document.getElementById('stop').hidden=false;};
const poll=setInterval(()=>{if(!document.hidden&&!busy)send('get');},5000);window.addEventListener('pagehide',stop);window.addEventListener('pageshow',()=>{if(!document.hidden)send('get');});send('get');

</script></body></html>` };
}
