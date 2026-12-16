import {createActivityRecord} from './activity.utils';
const states=['BOOKED','PICKED_UP','IN_TRANSIT','AT_PARK','OUT_FOR_DELIVERY'] as const;
/** One private in-app nudge per shipment and phase, no guessed ETA or delivery confirmation. */
export async function deliveryFollowups(client:any,now=Date.now(),notify=createActivityRecord){
  const cutoff=new Date(now-24*3600000).toISOString();
  let sent=0;
  for(const status of states){
    const r=await client.models.Shipment.shipmentsByStatus({status,createdAt:{le:cutoff}},{limit:50,sortDirection:'DESC'});
    if(r.errors?.length||!Array.isArray(r.data))throw Error('DELIVERY_FOLLOWUP_READ_FAILED');
    for(const s of r.data){
      if(s.status!==status||s.createdAt>cutoff||s.returnForDisputeId||s.issueOpenAt)continue;
      const a=await client.models.Agreement.get({id:s.agreementId});
      if(a.errors?.length)throw Error('DELIVERY_FOLLOWUP_READ_FAILED');
      const d=a.data;
      if(!d||d.activeShipmentId!==s.id||d.senderId!==s.buyerId||d.recipientId!==s.sellerId||!['FUNDED','IN_PROGRESS'].includes(d.status))continue;
      // Recheck the live shipment before sending; a stale GSI is not a delivery claim.
      const live=await client.models.Shipment.get({id:s.id});
      if(live.errors?.length)throw Error('DELIVERY_FOLLOWUP_READ_FAILED');
      if(live.data?.status!==status||live.data?.issueOpenAt)continue;
      for(const [uid,side] of [[d.senderId,'buyer'],[d.recipientId,'seller']]){
        if(!uid||String(uid).startsWith('guest-'))continue;
        const id='DELIVERY-FOLLOWUP-'+s.id+'-'+status+'-'+side;
        const existing=await client.models.Activity.get({id});
        if(existing.errors?.length)throw Error('DELIVERY_FOLLOWUP_READ_FAILED');
        if(existing.data)continue;
        await notify(client,uid,'DELIVERY','Check delivery progress',side==='buyer'?'Your shipment was still in progress when checked. Open Cleer for the latest status or report a delivery issue.':'Check your shipment in Cleer and update the buyer if needed. Do not request release until the delivery requirements are met.',d.id,undefined,undefined,id);
        sent++;
      }
    }
    if(r.nextToken)console.warn('DELIVERY_FOLLOWUP_BACKLOG');
  }
  return sent;
}
