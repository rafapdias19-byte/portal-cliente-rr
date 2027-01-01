const enc = new TextEncoder();
const b64 = (v: Uint8Array) => btoa(String.fromCharCode(...v)).replace(/\+/g,"-").replace(/\//g,"_").replace(/=+$/,"");
const dec = (s: string) => Uint8Array.from(atob(s.replace(/-/g,"+").replace(/_/g,"/").padEnd(Math.ceil(s.length/4)*4,"=")), c=>c.charCodeAt(0));
const json = (status:number, data:unknown) => new Response(JSON.stringify(data), {status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const hosts = new Set(["fcm.googleapis.com","updates.push.services.mozilla.com","web.push.apple.com","push.services.mozilla.com"]);
async function authorized(req:Request) {
  const expected = Deno.env.get("RR_PUSH_JOB_SECRET") || "";
  const supplied = req.headers.get("x-rr-job-secret") || "";
  if(expected.length < 24 || !supplied || supplied.length > 2048) return false;
  const a = new Uint8Array(await crypto.subtle.digest("SHA-256",enc.encode(expected)));
  const b = new Uint8Array(await crypto.subtle.digest("SHA-256",enc.encode(supplied)));
  let diff=0; for(let i=0;i<a.length;i++) diff |= a[i]^b[i];
  return diff===0;
}
async function vapid() {
  const raw = JSON.parse(Deno.env.get("RR_PUSH_VAPID_JWK") || "{}");
  const jwk = raw.privateKey || raw.privateJwk || raw;
  if(jwk.kty!=="EC" || jwk.crv!=="P-256" || !jwk.d || !jwk.x || !jwk.y) throw Error("config");
  const x=dec(jwk.x), y=dec(jwk.y);
  if(x.length!==32 || y.length!==32 || dec(jwk.d).length!==32) throw Error("config");
  const point=new Uint8Array(65);point[0]=4;point.set(x,1);point.set(y,33);
  const key=await crypto.subtle.importKey("jwk",{kty:"EC",crv:"P-256",x:jwk.x,y:jwk.y,d:jwk.d},{name:"ECDSA",namedCurve:"P-256"},false,["sign"]);
  const sub=Deno.env.get("RR_PUSH_VAPID_SUBJECT") || "";
  if(!/^mailto:[^\s@]+@[^\s@]+$|^https:\/\/[^\s]+$/.test(sub)) throw Error("config");
  const pub=await crypto.subtle.importKey("raw",point,{name:"ECDSA",namedCurve:"P-256"},false,["verify"]);
  const check=enc.encode("RR VAPID configuration");
  const sig=await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},key,check);
  if(!await crypto.subtle.verify({name:"ECDSA",hash:"SHA-256"},pub,sig,check)) throw Error("config");
  return {key,publicKey:b64(point),sub};
}
async function db(table:string,params:Record<string,string>) {
  const base=Deno.env.get("SUPABASE_URL");
  const role=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if(!base||!role) throw Error("db");
  const u=new URL("/rest/v1/"+table,base);
  for(const [k,v] of Object.entries(params))u.searchParams.set(k,v);
  const r=await fetch(u,{headers:{apikey:role,Authorization:"Bearer "+role},redirect:"error",signal:AbortSignal.timeout(8000)});
  if(!r.ok)throw Error("db");
  return await r.json();
}
// Candidate only; targeted health/test mode, no queue or production deployment.
async function activity(empresa:string) {
  const rows=await db("rr_empresas",{select:"id,ativa,atividade_alterada_em",id:"eq."+empresa,limit:"1"});
  if(!Array.isArray(rows))throw Error("db");
  if(rows.length!==1)return null;
  const row=rows[0];
  if(row.id!==empresa||row.ativa!==true)return null;
  if(row.atividade_alterada_em!==null&&typeof row.atividade_alterada_em!=="string")throw Error("db");
  return {transition:row.atividade_alterada_em as string|null};
}
Deno.serve(async(req)=>{
  if(req.method!=="POST")return json(405,{error:"method"});
  if(!await authorized(req))return json(401,{error:"unauthorized"});
  let body;
  try { const raw=await req.text(); if(raw.length>2048)return json(413,{error:"request"});body=JSON.parse(raw); } catch{return json(400,{error:"request"});}
  if(!body||!["health","test"].includes(body.action))return json(400,{error:"action"});
  try{
    const v=await vapid();
    if(body.action==="health")return json(200,{ok:true,publicKey:v.publicKey,mode:"targeted_test_only"});
    if(typeof body.user_id!=="string"||typeof body.empresa_id!=="string"||!uuid.test(body.user_id)||!uuid.test(body.empresa_id))return json(400,{error:"target"});
    const initial=await activity(body.empresa_id);
    if(!initial)return json(403,{error:"inactive_or_unavailable"});
    const linked=await db("rr_vinculos",{select:"user_id",user_id:"eq."+body.user_id,empresa_id:"eq."+body.empresa_id,limit:"1"});
    if(!linked.length)return json(403,{error:"not_linked"});
    const devices=await db("rr_push_dispositivos",{select:"endpoint",user_id:"eq."+body.user_id,limit:"10"});
    let accepted=0,failed=0,expired=0,skipped=0;
    for(const device of devices){
      try{
        const u=new URL(device.endpoint);
        if(u.protocol!=="https:"||u.port||u.username||u.password||u.hash||!hosts.has(u.hostname)){skipped++;continue;}
        const stillLinked=await db("rr_vinculos",{select:"user_id",user_id:"eq."+body.user_id,empresa_id:"eq."+body.empresa_id,limit:"1"});
        const stillDevice=await db("rr_push_dispositivos",{select:"user_id",user_id:"eq."+body.user_id,endpoint:"eq."+device.endpoint,limit:"1"});
        if(!stillLinked.length||!stillDevice.length){skipped++;continue;}
        const unsigned=b64(enc.encode(JSON.stringify({typ:"JWT",alg:"ES256"})))+"."+b64(enc.encode(JSON.stringify({aud:u.origin,exp:Math.floor(Date.now()/1000)+3600,sub:v.sub})));
        const sig=await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},v.key,enc.encode(unsigned));
        // Recheck immediately before sending, including inactivation/reactivation.
        const current=await activity(body.empresa_id);
        if(!current||current.transition!==initial.transition){skipped++;continue;}
        const r=await fetch(u,{method:"POST",headers:{Authorization:"vapid t="+unsigned+"."+b64(new Uint8Array(sig))+", k="+v.publicKey,TTL:"60",Urgency:"normal"},redirect:"error",signal:AbortSignal.timeout(5000)});
        if(r.ok)accepted++;else if(r.status===404||r.status===410)expired++;else failed++;
        await r.body?.cancel().catch(()=>{});
      }catch{failed++;}
    }
    return json(200,{ok:failed===0,devices:devices.length,accepted,failed,expired,skipped});
  }catch{return json(500,{error:"configuration_or_database"});}
});