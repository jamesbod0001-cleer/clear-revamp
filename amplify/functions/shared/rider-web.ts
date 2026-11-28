import { randomBytes } from 'node:crypto';
import { sha256, appendDeliveryEvent } from './proof-chain';
import { fail } from './auth.utils';
import { bookFundedRiderShipment } from './rider-payments';
import { riderPayeeAction, type RiderVerificationDeps } from './rider-payee';
import { checkAtDoor } from './door-check';

export type RiderPayeeDeps = RiderVerificationDeps & { banks(): Promise<{ code: string; name: string }[]> };
const PAYABLE = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'];

/** What the rider may see about their own fee: never the requester's identity or the item price. */
async function riderPayment(client: any, s: any) {
  if (!s.riderFeeAgreementId) return null;
  const fee = (await client.models.Agreement.get({ id: s.riderFeeAgreementId })).data;
  if (!fee || fee.deliveryShipmentId !== s.id || fee.recipientId !== s.riderUserId) return null;
  const rider = s.riderUserId ? (await client.models.User.get({ id: s.riderUserId })).data : null;
  return { amount: fee.amount, currency: fee.currency ?? 'NGN', status: fee.status, accepted: !!fee.acceptedAt,
    needsIdentity: !rider || !['NIN', 'BUSINESS'].includes(rider.kycTier),
    bankLast4: fee.acceptedAt && /^\d{10}$/.test(fee.recipientAccountNumber ?? '') ? fee.recipientAccountNumber.slice(-4) : null };
}

export async function riderWebAction(client: any, input: any, apply: (s: any, op: string, arg: string, source: string) => Promise<string>, payee?: RiderPayeeDeps): Promise<any> {
  if (!/^[A-Za-z0-9_-]{43}$/.test(input.riderToken ?? '')) fail('INVALID_LINK');
  const access = await client.models.RiderAccess.get({ id: sha256(input.riderToken) });
  const link = access.data;
  if (access.errors?.length || !link || !Number.isFinite(Date.parse(link.expiresAt)) || Date.parse(link.expiresAt) <= Date.now()) fail('LINK_EXPIRED');
  const { data: stored } = await client.models.Shipment.get({ id: link.shipmentId });
  if (!stored || stored.method !== 'RIDER' || stored.riderPhone !== link.phone) fail('LINK_EXPIRED');
  const { data: agreement } = await client.models.Agreement.get({ id: stored.agreementId });
  if (!agreement || agreement.activeShipmentId !== stored.id) fail('NOT_ACTIVE');
  const s = PAYABLE.includes(agreement.status) ? await bookFundedRiderShipment(client, stored) : stored;
  const canAct = ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY', 'ISSUE'].includes(s.status) && PAYABLE.includes(agreement.status);
  if (input.action === 'get') return { ref: s.riderRef, status: s.status, agreementStatus: agreement.status, canAct, payment: await riderPayment(client, s) };
  if (input.action === 'banks' || input.action === 'payee') {
    if (!payee) fail('PAYMENTS_UNAVAILABLE');
    if (!PAYABLE.includes(agreement.status)) fail('NOT_ACTIVE');
    if (input.action === 'banks') return { banks: await payee.banks() };
    return riderPayeeAction(client, link, s, input, payee);
  }
  if (!canAct) fail(s.status === 'CREATED' && s.riderFeeAgreementId ? 'RIDER_FEE_UNPAID' : 'NOT_ACTIVE');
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
  // The code only counts at the door. A rider with no recent location (or an address with no coordinates) is not blocked.
  if (op === '3' && checkAtDoor(s.dropoff, { lat: s.lastLat, lng: s.lastLng, at: s.lastLocationAt }) === 'TOO_FAR') {
    fail('NOT_AT_DESTINATION', 'You do not seem to be at the delivery address yet. Share your location again at the door, then enter the code.');
  }
  if (op === '4' && arg.length < 5) fail('NOTE_REQUIRED');
  return { ok: true, message: await apply(s, op, arg, 'RIDER_WEB') };
}

export function riderWebPage() {
  const nonce = randomBytes(16).toString('base64');
  return { statusCode: 200, headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer',
    'Content-Security-Policy': `default-src 'none'; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'` },
    body: `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Cleer delivery</title><style nonce="${nonce}">body{font:16px system-ui;max-width:440px;margin:32px auto;padding:20px;color:#030551}button,input,select{font:inherit;padding:14px;margin:8px 0;width:100%;box-sizing:border-box}button{background:#60e491;border:0;border-radius:10px;color:#030551}button:disabled{opacity:.45}p{line-height:1.5}section{border:1px solid #c0dfff;border-radius:12px;padding:16px;margin:16px 0}label{display:block;margin-top:8px}.check{display:flex;gap:10px;align-items:flex-start}.check input{width:auto;margin-top:4px}.muted{color:#4a4c7a;font-size:14px}</style></head><body><h1>Cleer delivery</h1><p id="status" role="status">Checking your delivery…</p><p id="message" role="status" aria-live="polite"></p>
<section id="pay" hidden><h2>Your delivery fee</h2><p id="payStatus"></p>
<div id="payForm" hidden><p class="muted">Cleer holds the fee in escrow and pays it to your bank account after the buyer confirms delivery. The account must be in your own name.</p>
<div id="idFields" hidden><label for="idType">ID type</label><select id="idType"><option value="NIN">NIN</option><option value="BVN">BVN</option></select><label for="identifier">11-digit number</label><input id="identifier" inputmode="numeric" maxlength="11" autocomplete="off"><label for="selfie">Selfie</label><input id="selfie" type="file" accept="image/*" capture="user"><p class="muted">Used once to confirm the number belongs to you. Your NIN or BVN is not stored in full.</p></div>
<label for="bank">Bank</label><select id="bank"><option value="">Loading banks…</option></select><label for="account">Account number</label><input id="account" inputmode="numeric" maxlength="10" autocomplete="off">
<label class="check"><input id="accept" type="checkbox"><span id="acceptText">I accept this fee for this delivery.</span></label><button id="payee">Verify and accept fee</button></div></section>
<section id="delivery"><p>Only enter the buyer’s handover code after they have inspected the item. Sharing your location is optional and stops when you close or hide this page.</p><button id="pickup">Picked up</button><button id="onway">On the way</button><input id="code" inputmode="numeric" maxlength="6" placeholder="Buyer’s 6-digit code" aria-label="Buyer’s handover code"><button id="delivered">Confirm delivery</button><input id="note" maxlength="500" placeholder="Describe a problem" aria-label="Describe a problem"><button id="problem">Report problem</button><button id="location">Share location</button><button id="stop" hidden>Stop sharing</button></section><script nonce="${nonce}">
const token=location.hash.slice(1);history.replaceState(null,'',location.pathname);const $=id=>document.getElementById(id),status=$('status'),message=$('message');let busy=false,watch=null,last=0,current=null,banksLoaded=false;
const naira=n=>'₦'+Number(n).toLocaleString('en-NG',{maximumFractionDigits:2});
const PAY={AWAITING_RECIPIENT:'Accept your fee and add your bank account to start.',AWAITING_FUNDING:'Fee accepted. Waiting for the requester to pay it into escrow. Do not pick up yet.',FUNDED:'Fee secured in escrow. You are paid after the buyer confirms delivery.',IN_PROGRESS:'Fee secured in escrow. You are paid after the buyer confirms delivery.',READY_FOR_RELEASE:'Delivery confirmed. Your payout is being prepared.',PROCESSING_RELEASE:'Delivery confirmed. Your payout is being sent.',RELEASED:'Paid to your bank account.',DISPUTED:'Your fee is on hold while Cleer reviews a problem.',CANCELLED:'This fee was cancelled.',REJECTED:'This fee was cancelled.'};
function controls(){for(const action of ['pickup','onway','delivered','problem','location']){let allowed=current&&current.canAct;if(action==='pickup')allowed=allowed&&current.status==='BOOKED';if(action==='onway'||action==='delivered')allowed=allowed&&['PICKED_UP','IN_TRANSIT','OUT_FOR_DELIVERY'].includes(current.status);$(action).disabled=busy||!allowed;}$('payee').disabled=busy;}
async function post(action,extra={}){const r=await fetch(location.pathname,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({riderToken:token,action,...extra})});const d=await r.json();if(!r.ok)throw new Error(d.message||'Request failed');return d;}
function showPayment(p){$('pay').hidden=!p;if(!p)return;$('payStatus').textContent=naira(p.amount)+' · '+(PAY[p.status]||p.status.replaceAll('_',' '))+(p.bankLast4?' Account ending '+p.bankLast4+'.':'');const open=p.status==='AWAITING_RECIPIENT';$('payForm').hidden=!open;$('idFields').hidden=!p.needsIdentity;$('acceptText').textContent='I accept '+naira(p.amount)+' for this delivery.';if(open&&!banksLoaded){banksLoaded=true;post('banks').then(d=>{const sel=$('bank');sel.innerHTML='<option value="">Choose your bank</option>';for(const b of d.banks){const o=document.createElement('option');o.value=b.code;o.textContent=b.name;sel.appendChild(o);}}).catch(e=>{banksLoaded=false;$('bank').innerHTML='<option value="">Banks unavailable</option>';message.textContent=e.message;});}}
async function send(action,extra={}){if(busy)return;busy=true;controls();try{const d=await post(action,extra);if(action==='get'){current=d;showPayment(d.payment);const waiting=d.status==='CREATED'&&d.payment;status.textContent='Delivery '+d.ref+' · '+(waiting?'waiting for fee':d.status.replaceAll('_',' '))+(d.canAct||waiting?'':' · Updates closed ('+d.agreementStatus.replaceAll('_',' ')+')');if(!d.canAct)stop();}else message.textContent=d.message||'Update recorded';return d;}catch(e){message.textContent=e.message;if(action==='get'){current=null;stop();}}finally{busy=false;controls();if(action!=='get'&&action!=='location')send('get');}}
for(const action of ['pickup','onway','delivered','problem'])$(action).onclick=()=>send(action,{code:$('code').value,note:$('note').value});
async function selfieJpeg(file){const img=await createImageBitmap(file);const scale=Math.min(1,720/Math.max(img.width,img.height));const c=document.createElement('canvas');c.width=Math.round(img.width*scale);c.height=Math.round(img.height*scale);c.getContext('2d').drawImage(img,0,0,c.width,c.height);return c.toDataURL('image/jpeg',0.82).split(',')[1];}
$('payee').onclick=async()=>{if(!$('accept').checked){message.textContent='Tick the box to accept the fee.';return;}if(!$('bank').value||!/^\\d{10}$/.test($('account').value)){message.textContent='Choose your bank and enter your 10-digit account number.';return;}const extra={acceptFee:true,bankCode:$('bank').value,accountNumber:$('account').value};if(current&&current.payment&&current.payment.needsIdentity){const f=$('selfie').files[0];if(!/^\\d{11}$/.test($('identifier').value)||!f){message.textContent='Enter your 11-digit NIN or BVN and take a selfie.';return;}try{extra.selfie=await selfieJpeg(f);}catch{message.textContent='That photo could not be read. Take another selfie.';return;}extra.idType=$('idType').value;extra.identifier=$('identifier').value;}message.textContent='Verifying…';await send('payee',extra);};
function stop(){if(watch!==null)navigator.geolocation.clearWatch(watch);watch=null;$('stop').hidden=true;}$('stop').onclick=stop;
document.addEventListener('visibilitychange',()=>{if(document.hidden)stop();else send('get');});
$('location').onclick=()=>{if(!navigator.geolocation){message.textContent='Location is not available on this device.';return;}if(watch!==null)return;watch=navigator.geolocation.watchPosition(p=>{if(Date.now()-last<15000||busy)return;last=Date.now();send('location',{lat:p.coords.latitude,lng:p.coords.longitude,accuracyM:p.coords.accuracy});},()=>{message.textContent='Location permission was not granted.';stop();},{enableHighAccuracy:true,maximumAge:10000});$('stop').hidden=false;};
setInterval(()=>{if(!document.hidden&&!busy&&$('payForm').hidden)send('get');},5000);window.addEventListener('pagehide',stop);window.addEventListener('pageshow',()=>{if(!document.hidden)send('get');});send('get');
</script></body></html>` };
}
