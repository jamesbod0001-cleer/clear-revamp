/** Routing only. Never decides credibility, refunds, release or liability. */
export function disputeTriage(reason:string,amount:number,late:boolean,shipment?:{status?:string|null;issueOpenAt?:string|null}|null){
  const contradictedDelivery=reason==='item_not_received'&&['DELIVERED','CONFIRMED'].includes(shipment?.status??'');
  const priority=late||amount>=500000||contradictedDelivery||!!shipment?.issueOpenAt?'HIGH':'NORMAL';
  const evidence=reason==='item_not_received'?'Review shipment events and handover proof; obtain both accounts.':reason==='damaged'||reason==='not_as_described'?'Compare listing/terms with packing and buyer photos.':reason==='work_not_done'?'Compare agreed milestones and work evidence.':reason==='identity_mismatch'?'Compare the IMEI or VIN the seller recorded with the buyer’s photo of the phone’s *#06# screen or the car papers.':'Review agreement, messages and both parties’ accounts.';
  return {priority,evidence};
}
