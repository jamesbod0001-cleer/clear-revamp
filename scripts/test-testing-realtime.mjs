// Receives ephemeral JWTs through stdin; never prints tokens or record contents.
import {createInterface} from 'node:readline';
const line = await new Promise(resolve => {const r=createInterface({input:process.stdin});r.once('line',v=>{r.close();resolve(v);});});
const input=JSON.parse(line), sockets=[], received=new Set(), transportErrors=[];
const timer=setTimeout(()=>{console.log(JSON.stringify({error:'Realtime test timed out'}));for(const s of sockets)s.close();process.exit(1);},45000);
try {
 await Promise.all(Object.entries(input.tokens).map(([role,token])=>new Promise((resolve,reject)=>{
  const host=new URL(input.url).host,auth={host,Authorization:token};
  const endpoint=input.url.replace('https://','wss://').replace('.appsync-api.','.appsync-realtime-api.');
  const ws=new WebSocket(endpoint,['graphql-ws','header-'+Buffer.from(JSON.stringify(auth)).toString('base64url')]);sockets.push(ws);
  ws.onopen=()=>ws.send(JSON.stringify({type:'connection_init'}));
  ws.onerror=()=>{transportErrors.push(role);reject(new Error('WebSocket transport failed for '+role));};
  ws.onclose=()=>transportErrors.push(role);
  ws.onmessage=event=>{
   const m=JSON.parse(event.data);
   if(m.type==='connection_ack')ws.send(JSON.stringify({id:role,type:'start',payload:{data:JSON.stringify({query:'subscription {onCreateLiveChange {id kind entityId agreementId createdAt}}'}),extensions:{authorization:auth}}}));
   if(m.type==='start_ack')resolve();
   if(m.type==='error'||m.type==='connection_error')reject(new Error('Subscription rejected for '+role));
   if(m.type==='data'&&m.payload?.data?.onCreateLiveChange?.entityId===input.entityId)received.add(role);
  };
 })));
 console.log('READY');
 await new Promise(resolve=>setTimeout(resolve,15000));
 if(transportErrors.length)throw new Error('Subscription transport failed during observation');
 console.log(JSON.stringify({received:[...received]}));
} catch(e){console.log(JSON.stringify({error:e.message}));process.exitCode=1;}
finally{clearTimeout(timer);for(const ws of sockets)ws.close();}
