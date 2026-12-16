/** Bounded recent pending collections; daily ledger sweep remains the full backstop.
 * No new checkout or charge is created by this worker. */
export async function sweepPendingCollections(client:any,refresh:(id:string)=>Promise<unknown>,now=Date.now()){
  const since=new Date(now-2*3600000).toISOString(), until=new Date(now-60000).toISOString();
  let nextToken:string|undefined, checked=0, failed=0;
  const seen=new Set<string>();
  for(let page=0;page<4;page++){
    const r=await client.models.Transaction.transactionsByStatusAndDate({status:'PENDING',createdAt:{between:[since,until]}},{limit:25,nextToken,sortDirection:'DESC'});
    if(r.errors?.length||!Array.isArray(r.data))throw Error('RECONCILE_CHECK_FAILED');
    for(const t of r.data){
      if(t.status!=='PENDING'||typeof t.id!=='string'||typeof t.createdAt!=='string'||t.createdAt<since||t.createdAt>until||seen.has(t.id))continue;
      seen.add(t.id);
      try{await refresh(t.id);checked++;}catch{failed++;console.warn('RECONCILE_CHECK_FAILED',t.id);}
    }
    nextToken=r.nextToken??undefined;
    if(!nextToken)break;
  }
  if(nextToken)console.warn('RECONCILE_PENDING_BACKLOG');
  return {checked,failed,partial:!!nextToken};
}
