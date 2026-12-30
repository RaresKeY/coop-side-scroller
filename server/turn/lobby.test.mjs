import {handle,PrivateLobbies} from './worker.mjs';
const check=(value,message='assertion failed')=>{if(!value)throw new Error(message);};
const sha256Hex=async value=>Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(value))),b=>b.toString(16).padStart(2,'0')).join('');
const testPrivateHash=await sha256Hex('test-private');
function fixture() {
 const store=new Map();let alarm=null,queue=Promise.resolve();
 const state={storage:{get:async k=>structuredClone(store.get(k)),list:async({prefix,limit})=>new Map([...store].filter(([k])=>k.startsWith(prefix)).slice(0,limit).map(([k,v])=>[k,structuredClone(v)])),put:async(k,v)=>{const entries=typeof k==='string'?{[k]:v}:k;for(const [key,value] of Object.entries(entries)){check(new TextEncoder().encode(JSON.stringify(value)).length<2000000,'SQLite value limit exceeded');store.set(key,structuredClone(value));}},delete:async k=>store.delete(k),setAlarm:async t=>{alarm=t;},deleteAlarm:async()=>{alarm=null;}},blockConcurrencyWhile:fn=>{const next=queue.then(fn);queue=next.catch(()=>{});return next;}};
 const object=new PrivateLobbies(state);
 const env={TURN_KEY_ID:'key',TURN_KEY_TOKEN:'master',PLAYTEST_TOKEN_SHA256:testPrivateHash,INVITE_EXPIRES_AT:String(Date.now()/1000+600|0),ISSUE_LIMIT:{limit:()=>({success:true})},TOTAL_LIMIT:{limit:()=>({success:true})},LOBBY_LIMIT:{limit:()=>({success:true})},LOBBY_TOTAL:{limit:()=>({success:true})},LOBBIES:{idFromName:x=>x,get:()=>object}};
 const call=async(data,extra={})=>{const r=await handle(new Request('https://issuer.example/v1/lobby',{method:'POST',headers:{Origin:'https://rareskey.github.io',Authorization:'Bearer test-private',...extra},body:JSON.stringify({version:1,...data})}),env);return [r.status,await r.json()];};
 return {call,object,store,env,alarm:()=>alarm};
}
const host='1'.repeat(32),guest='2'.repeat(32),third='3'.repeat(32);
const signal=(type,session='a'.repeat(32))=>btoa(JSON.stringify({game:'ember-coop',version:1,protocol:1,session,type,sdp:'v=0\r\n',ice:[['0',0,'candidate:fixture']]}));
Deno.test('Every lobby action requires a valid key/origin/expiry and limiter, never mints TURN',async()=>{
 const f=fixture();
 for(const action of ['list','create','join','sync','leave']) {
  check((await f.call({action},{Authorization:'Bearer wrong'}))[0]===401);
  check((await f.call({action},{Origin:'https://evil.example'}))[0]===403);
 }
 f.env.INVITE_EXPIRES_AT='0';check((await f.call({action:'list'}))[0]===403);
 f.env.INVITE_EXPIRES_AT=String(Date.now()/1000+600|0);
 f.env.LOBBY_LIMIT.limit=()=>({success:false});check((await f.call({action:'list'}))[0]===429);
});
Deno.test('Atomic two-player join, idempotent creation, safe listing and seat ownership',async()=>{
 const f=fixture();const [status,room]=await f.call({action:'create',seat:host,name:'Friends',retryCapable:true});check(status===200&&room.retrySupported,'Create must advertise retry before first sync');
 const repeated=(await f.call({action:'create',seat:host,name:'Retry'}))[1];
 check(repeated.id===room.id&&repeated.retrySupported);
 const list=(await f.call({action:'list'}))[1];check(list.rooms.length===1);check(!JSON.stringify(list).includes(host));
 const joins=await Promise.all([guest,third].map(seat=>f.call({action:'join',id:room.id,seat,retryCapable:true})));
 check(joins.filter(r=>r[0]===200).length===1&&joins.filter(r=>r[0]===409).length===1);
 check(joins.find(r=>r[0]===200)[1].retrySupported,'Join must advertise retry before first sync');
 const rejectedSeat=joins[0][0]===409?guest:third;
 check((await f.call({action:'list'}))[1].rooms.length===0);
 check((await f.call({action:'sync',id:room.id,seat:rejectedSeat}))[0]===403);
 check((await f.call({action:'leave',id:room.id,seat:rejectedSeat}))[0]===403);
});
Deno.test('Offer/answer automatic exchange validates role/session and purges after both ready',async()=>{
 const f=fixture();const room=(await f.call({action:'create',seat:host,name:'Friends'}))[1];
 await f.call({action:'join',id:room.id,seat:guest});
 const sync=(seat,extra={})=>f.call({action:'sync',id:room.id,seat,...extra});
 check((await sync(host,{signal:signal('answer')}))[0]===400);
 check((await sync(host,{signal:signal('offer')}))[0]===200);
 check((await sync(guest))[1].signal===signal('offer'));
 check((await sync(guest,{signal:signal('answer','b'.repeat(32))}))[0]===409);
 check((await sync(guest,{signal:signal('answer')}))[0]===200);
 check((await sync(host))[1].signal===signal('answer'));
 check((await sync(host,{signal:signal('offer','c'.repeat(32))}))[0]===409);
 check((await sync(host,{ready:true}))[1].complete===false);
 check((await sync(guest,{ready:true}))[1].complete===true);
 check((await sync(host))[0]===404);check([...f.store.keys()].filter(k=>k.startsWith('room:')).length===0);check(f.alarm()!==null);
});
Deno.test('Malformed/oversized signals, capacity, lease expiry, alarm cleanup and explicit leave',async()=>{
 const f=fixture();let room;
 for(let i=1;i<=32;i++)room=(await f.call({action:'create',seat:i.toString(16).padStart(32,'0'),name:'Room'}))[1];
 check((await f.call({action:'create',seat:'f'.repeat(32),name:'Full'}))[0]===429);
 check((await f.call({action:'sync',id:room.id,seat:(32).toString(16).padStart(32,'0'),signal:'x'.repeat(70000)}))[0]===400);
 for(const r of f.store.values())r.hostSeen=0;
 await f.object.alarm();check([...f.store.keys()].filter(k=>k.startsWith('room:')).length===0);check(f.alarm()!==null);
 room=(await f.call({action:'create',seat:host,name:'Leave'}))[1];
 check((await f.call({action:'leave',id:room.id,seat:host}))[0]===200);
 check((await f.call({action:'list'}))[1].rooms.length===0);
});

Deno.test('Guest lease and absolute setup lifetime expire even while host renews',async()=>{
 const f=fixture();
 for(const kind of ['guest','absolute']) {
  const room=(await f.call({action:'create',seat:host,name:'Lease'}))[1];
  await f.call({action:'join',id:room.id,seat:guest});
  const stored=f.store.get('room:'+room.id);
  if(kind==='guest')stored.guestSeen=0;else stored.expires=0;
  check((await f.call({action:'sync',id:room.id,seat:host}))[0]===404);
  check([...f.store.keys()].filter(k=>k.startsWith('room:')).length===0);
 }
});
Deno.test('Lobby preflight, shared limit and unavailable directory are bounded and redacted',async()=>{
 const f=fixture();
 const preflight=await handle(new Request('https://issuer.example/v1/lobby',{method:'OPTIONS',headers:{Origin:'https://rareskey.github.io','Access-Control-Request-Method':'POST','Access-Control-Request-Headers':'authorization,content-type'}}),f.env);
 check(preflight.status===204);
 f.env.LOBBY_TOTAL.limit=()=>({success:false});check((await f.call({action:'list'}))[0]===429);
 f.env.LOBBY_TOTAL.limit=()=>({success:true});
 f.env.LOBBIES.get=()=>{throw new Error('internal-secret');};
 const [status,body]=await f.call({action:'list'});check(status===503 && !JSON.stringify(body).includes('internal-secret'));
});

Deno.test('32 rooms with large valid offer/answer messages fit individual SQLite values',async()=>{
 const f=fixture();
 const large=type=>btoa(JSON.stringify({game:'ember-coop',version:1,protocol:1,session:'a'.repeat(32),type,sdp:'v=0'+ 'x'.repeat(32760),ice:Array.from({length:16},()=>['0',0,'candidate:'+ 'x'.repeat(900)])}));
 const offer=large('offer'),answer=large('answer');check(offer.length>60000&&offer.length<65536);
 for(let i=1;i<=32;i++) {
  const seat=i.toString(16).padStart(32,'0'),other=(100+i).toString(16).padStart(32,'0');
  const [status,room]=await f.call({action:'create',seat,name:'Capacity'});check(status===200);
  check((await f.call({action:'join',id:room.id,seat:other}))[0]===200);
  check((await f.call({action:'sync',id:room.id,seat,signal:offer}))[0]===200);
  check((await f.call({action:'sync',id:room.id,seat:other,signal:answer}))[0]===200);
 }
 const rooms=[...f.store].filter(([k])=>k.startsWith('room:')).map(([,r])=>r);
 check(rooms.length===32);check(rooms.reduce((n,r)=>n+r.offer.length+r.answer.length,0)>2000000);
});
Deno.test('Initial single-value records migrate without losing reserved seats or signals',async()=>{
 const f=fixture();const room=(await f.call({action:'create',seat:host,name:'Existing'}))[1];
 await f.call({action:'sync',id:room.id,seat:host,signal:signal('offer')});
 const existing=f.store.get('room:'+room.id);f.store.clear();f.store.set('rooms',{[room.id]:existing});
 check((await f.call({action:'list'}))[1].rooms[0].id===room.id);
 check(!f.store.has('rooms')&&f.store.has('room:'+room.id));
 check((await f.call({action:'join',id:room.id,seat:guest}))[0]===200);
 check((await f.call({action:'sync',id:room.id,seat:guest}))[1].signal===signal('offer'));
});
Deno.test('Operator journal read, browser isolation and correlated room cleanup',async()=>{
 const f=fixture();f.env.DIAGNOSTIC_READ_TOKEN='operator-only';f.env.DIAGNOSTIC_LIMIT={limit:()=>({success:true})};f.env.DIAGNOSTIC_TOTAL={limit:()=>({success:true})};
 const send=async(body,token='operator-only')=>{
  const response=await handle(new Request('https://issuer.example/v1/diagnostics',{method:'POST',headers:{Origin:'https://rareskey.github.io',Authorization:'Bearer '+token},body:JSON.stringify(body)}),f.env);
  return [response.status,await response.json()];
 };
 const report={version:1,build:'diagnostics-v1',attempt:'a'.repeat(16),events:[{event:'begin',ms:0,role:'solo'}]};
 check((await send(report,'test-private'))[0]===200);
 const [status,value]=await send({version:1,action:'read'});
 check(status===200,JSON.stringify(value));check(value.events.length===1,'Upload not retained');
 check((await send({action:'read'},'test-private'))[0]===400,'Playtester read journal');
});
Deno.test('Diagnostic journal bounds, expiry and reserved-action isolation',async()=>{
 const f=fixture();
 for(let i=0;i<270;i++)await f.object.fetch(new Request('https://diagnostics.internal/',{method:'POST',body:JSON.stringify({action:'diagnostics_record',entry:{kind:'lobby',attempt:'a'.repeat(16),status:404}})}));
 check(f.store.get('diagnostics').length===256,'Journal count bound failed');
 check((await f.call({action:'diagnostics_read'}))[0]===400,'Reserved journal action exposed');
 f.store.set('diagnostics',[{kind:'lobby',at:Date.now()-8*86400000}]);
 await f.object.alarm();check(!f.store.has('diagnostics'),'Old diagnostics retained');
});

Deno.test('Journal writes and other rooms cannot postpone the earliest seat lease',async()=>{
 const original=Date.now;let now=original();Date.now=()=>now;
 try {
  const f=fixture();const room=(await f.call({action:'create',seat:host,name:'First'}))[1];
  const deadline=f.store.get('room:'+room.id).hostSeen+300000;
  now+=45000;
  await f.call({action:'create',seat:third,name:'Second'});
  check(f.alarm()===deadline,'creation postponed the first lease');
  await f.object.fetch(new Request('https://diagnostics.internal/',{method:'POST',body:JSON.stringify({action:'diagnostics_record',entry:{kind:'browser'}})}));
  check(f.alarm()===deadline,'diagnostics postponed the first lease');
  now=deadline;await f.object.alarm();
  check(!f.store.has('room:'+room.id),'expired room retained');
  check(f.alarm()===deadline+45000,'next room lease not scheduled');
 } finally {Date.now=original;}
});

Deno.test('Continuous public diagnostic uploads do not retain an abandoned room',async()=>{
 const original=Date.now;let now=original();Date.now=()=>now;
 try {
  const f=fixture(),start=now;
  f.env.INVITE_EXPIRES_AT=String(Math.floor(now/1000)+3600);
  f.env.DIAGNOSTIC_LIMIT=f.env.DIAGNOSTIC_TOTAL={limit:()=>({success:true})};
  const room=(await f.call({action:'create',seat:host,name:'Abandoned'}))[1];
  let alarms=0;
  for(let i=1;i<=45;i++){
   now=start+i*15000;
   if(f.alarm()!==null&&f.alarm()<=now){await f.object.alarm();alarms++;}
   const response=await handle(new Request('https://issuer.example/v1/diagnostics',{method:'POST',headers:{Origin:'https://rareskey.github.io',Authorization:'Bearer test-private'},body:JSON.stringify({version:1,build:'diagnostics-v2',attempt:'a'.repeat(16),events:[{event:'begin',role:'client',ms:0}]})}),f.env);
   check(response.status===200,'diagnostic upload rejected');
   if(now-start>=300000)check(!f.store.has('room:'+room.id),'uploads retained an expired room');
  }
  check(alarms===1,'room expiry postponed or journal unnecessarily wakes every lease');
 } finally {Date.now=original;}
});

Deno.test('Compatibility retry is seat-authorized, idempotent and fences stale signals/readiness',async()=>{
 const f=fixture();const room=(await f.call({action:'create',seat:host,name:'Retry',retryCapable:true}))[1];
 await f.call({action:'join',id:room.id,seat:guest,retryCapable:true});
 const sync=(seat,extra={})=>f.call({action:'sync',id:room.id,seat,...extra});
 await sync(host,{signal:signal('offer'),ready:true});
 await sync(guest,{signal:signal('answer')});
 check((await sync(third,{retryTls:true}))[0]===403);
 check((await sync(host,{retryTls:'yes'}))[0]===400);
 check((await sync(host,{epoch:-1}))[0]===400);
 check((await sync(guest,{retryTls:true,epoch:0,ready:'yes'}))[0]===400,'Retry bypassed readiness validation');
 check((await sync(guest))[1].signal===signal('offer'),'Rejected retry changed room epoch/signals');
 const retried=(await sync(guest,{retryTls:true,epoch:0}))[1];
 check(retried.epoch===1&&retried.signal===''&&!retried.complete&&retried.retrySupported);
 // An old request cannot restore the prior offer or mark the new attempt ready.
 check((await sync(host,{signal:signal('offer'),ready:true}))[1].signal==='');
 const fresh=signal('offer','b'.repeat(32));
 check((await sync(host,{epoch:1,signal:fresh}))[0]===200);
 check((await sync(guest,{retryTls:true,epoch:0}))[1].epoch===1);
 check((await sync(host,{epoch:0,ready:'yes'}))[0]===400,'Stale epoch bypassed readiness validation');
 check((await sync(guest,{epoch:1}))[1].signal===fresh,'duplicate retry cleared fresh offer');
 check((await sync(guest,{epoch:1,signal:signal('answer','b'.repeat(32)),ready:true}))[1].complete===false,'stale readiness survived reset');
 check((await sync(host,{epoch:1,ready:true}))[1].complete===true);
});

Deno.test('Mixed client versions cannot strand a room in an unsupported TLS retry',async()=>{
 const f=fixture();
 const room=(await f.call({action:'create',seat:host,name:'Mixed',retryCapable:true}))[1];
 check(room.retrySupported);
 const joined=(await f.call({action:'join',id:room.id,seat:guest}))[1];
 check(!joined.retrySupported,'Legacy guest advertised retry support');
 const sync=(seat,extra={})=>f.call({action:'sync',id:room.id,seat,...extra});
 check((await sync(host,{retryTls:true}))[1].error==='retry_unsupported');
 check((await sync(host))[1].epoch===0,'Rejected retry changed epoch');
 // A capable client can also advertise on sync for rooms created before upgrade.
 check((await sync(guest,{retryCapable:true}))[1].retrySupported);
 check((await sync(host,{retryTls:true}))[1].epoch===1);
 check((await f.call({action:'join',id:room.id,seat:guest}))[1].error==='retry_unsupported','Old page joined a TLS retry it cannot follow');
 const early=fixture();
 const waiting=(await early.call({action:'create',seat:host,name:'Early',retryCapable:true}))[1];
 check((await early.call({action:'sync',id:waiting.id,seat:host,retryTls:true}))[1].epoch===1);
 check((await early.call({action:'join',id:waiting.id,seat:guest}))[0]===409,'Legacy late join accepted into TLS room');
 check((await early.call({action:'join',id:waiting.id,seat:guest,retryCapable:true}))[0]===200);
 check((await early.call({action:'sync',id:waiting.id,seat:guest}))[1].epoch===1,'Late capable guest did not learn TLS epoch');
 const legacy=fixture();
 const oldRoom=(await legacy.call({action:'create',seat:host,name:'Legacy'}))[1];
 check(!oldRoom.retrySupported);
 check(!(await legacy.call({action:'join',id:oldRoom.id,seat:guest,retryCapable:true}))[1].retrySupported,'Legacy host advertised retry support');
 check((await legacy.call({action:'sync',id:oldRoom.id,seat:guest,retryTls:true,retryCapable:true}))[0]===409);
 check((await legacy.call({action:'sync',id:oldRoom.id,seat:host,retryCapable:'yes'}))[0]===400);
});

Deno.test('Prediction protocols 2/3 work in separate matching pairs',async()=>{
 for(const protocol of [2,3]){
  const f=fixture();const room=(await f.call({action:'create',seat:host,name:'Prediction'}))[1];
  await f.call({action:'join',id:room.id,seat:guest});
  const code=(type,version=protocol)=>btoa(JSON.stringify({...JSON.parse(atob(signal(type))),protocol:version}));
  const sync=(seat,value)=>f.call({action:'sync',id:room.id,seat,signal:value});
  check((await sync(host,code('offer')))[0]===200);
  check((await sync(guest,code('answer',protocol===3?2:3)))[0]===409,'mixed protocol accepted');
  check((await sync(guest,code('answer')))[0]===200);
 }
});

Deno.test('Actively renewed rooms allow a late join for one hour, then expire',async()=>{
 const original=Date.now;let now=original();Date.now=()=>now;
 try {
  const f=fixture(),start=now;
  f.env.INVITE_EXPIRES_AT=String(Math.floor(now/1000)+7200);
  const room=(await f.call({action:'create',seat:host,name:'Late partner'}))[1];
  for(let minute=1;minute<60;minute++){
   now=start+minute*60000;
   check((await f.call({action:'sync',id:room.id,seat:host}))[0]===200,'Live host expired before one hour');
  }
  check((await f.call({action:'list'}))[1].rooms.some(r=>r.id===room.id));
  check((await f.call({action:'join',id:room.id,seat:guest}))[0]===200,'Late join rejected');
  now=start+3600000;
  check((await f.call({action:'sync',id:room.id,seat:host}))[1].error==='room_expired');
 } finally {Date.now=original;}
});

Deno.test('Social adapter envelope v2 cannot pair with the older RPC layout',async()=>{
 const f=fixture();const room=(await f.call({action:'create',seat:host,name:'Chat'}))[1];
 await f.call({action:'join',id:room.id,seat:guest});
 const code=(type,version)=>btoa(JSON.stringify({...JSON.parse(atob(signal(type))),protocol:3,version}));
 const sync=(seat,value)=>f.call({action:'sync',id:room.id,seat,signal:value});
 check((await sync(host,code('offer',2)))[0]===200);
 check((await sync(guest,code('answer',1)))[0]===409,'mixed RPC layouts accepted');
 check((await sync(guest,code('answer',2)))[0]===200);
});
