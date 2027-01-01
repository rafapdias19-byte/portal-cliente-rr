import {test} from 'node:test';
import assert from 'node:assert/strict';
const adminSecret='fixture-secret-not-real-123456789';
const company='10000000-0000-4000-8000-000000000001';
const user='20000000-0000-4000-8000-000000000001';
const endpoint='https://fcm.googleapis.com/fixture-no-network';
const pair=await crypto.subtle.generateKey({name:'ECDSA',namedCurve:'P-256'},true,['sign','verify']);
const jwk=await crypto.subtle.exportKey('jwk',pair.privateKey);
const env={RR_PUSH_JOB_SECRET:adminSecret,RR_PUSH_VAPID_JWK:JSON.stringify(jwk),RR_PUSH_VAPID_SUBJECT:'mailto:fixture@example.invalid',SUPABASE_URL:'http://127.0.0.1:54321',SUPABASE_SERVICE_ROLE_KEY:'fixture-only'};
let handler;
globalThis.Deno={env:{get:k=>env[k]},serve:fn=>{handler=fn;}};
await import('./rr-push-atividade-candidato.ts');
const response=(v,status=200)=>new Response(JSON.stringify(v),{status,headers:{'Content-Type':'application/json'}});
let state,external,reads,links,calls;
function setup(mode='active'){
 state=mode; external=0; reads=0; links=0; calls=0;
 globalThis.fetch=async(input,options)=>{
  calls++;
  const u=new URL(input);
  if(u.origin==='http://127.0.0.1:54321'){
   if(u.pathname.endsWith('/rr_empresas')){
    reads++;
    if(state==='missing')return response({error:'column missing'},400);
    if(state==='unknown')return response([]);
    const active=state!=='inactive'&&!(state==='inactiveLater'&&reads>1);
    const transition=state==='reactivated'&&reads>1?'2027-01-01T10:00:01Z':null;
    return response([{id:company,ativa:active,atividade_alterada_em:transition}]);
   }
   if(u.pathname.endsWith('/rr_vinculos')){links++;return response(state==='unlinked'||(state==='unlinkLater'&&links>1)?[]:[{user_id:user}]);}
   if(u.pathname.endsWith('/rr_push_dispositivos'))return response([{user_id:user,endpoint}]);
   throw Error('Unexpected DB path');
  }
  assert.equal(u.href,endpoint);assert.equal(options.method,'POST');external++;return new Response(null,{status:201});
 };
}
const request=(secret=adminSecret,action='test')=>handler(new Request('http://localhost',{method:'POST',headers:{'x-rr-job-secret':secret},body:JSON.stringify({action,user_id:user,empresa_id:company})}));
test('segredo invalido bloqueado antes de consultas',async()=>{setup();assert.equal((await request('errado')).status,401);assert.equal(calls,0);});
test('health nao envia push nem consulta empresa',async()=>{setup();assert.equal((await request(adminSecret,'health')).status,200);assert.equal(calls,0);});
test('empresa ativa com vinculo: uma entrega simulada',async()=>{setup();const r=await request();assert.equal(r.status,200);assert.equal((await r.json()).accepted,1);assert.equal(reads,2);assert.equal(external,1);});
for(const mode of ['inactive','unknown','unlinked'])test(mode+' bloqueia entrega',async()=>{setup(mode);assert.equal((await request()).status,403);assert.equal(external,0);});
test('esquema antigo ou erro de consulta falha fechado',async()=>{setup('missing');assert.equal((await request()).status,500);assert.equal(external,0);});
for(const mode of ['inactiveLater','reactivated','unlinkLater'])test(mode+' bloqueado durante processamento',async()=>{setup(mode);const r=await request();assert.equal(r.status,200);assert.equal((await r.json()).skipped,1);assert.equal(external,0);});
