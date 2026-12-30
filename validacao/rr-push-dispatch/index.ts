// RR Push — validação; não publicar antes de configurar os segredos e testar.
const env = (name: string) => Deno.env.get(name) || "";
const enc = new TextEncoder();
const b64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/=/g,"").replace(/\+/g,"-").replace(/\//g,"_");
const json64 = (data: unknown) => b64(enc.encode(JSON.stringify(data)));
const from64 = (s: string) => Uint8Array.from(atob(s.replace(/-/g,"+").replace(/_/g,"/").padEnd(Math.ceil(s.length/4)*4,"=")), c=>c.charCodeAt(0));
const reply = (body: unknown,status=200) => Response.json(body,{status,headers:{"Cache-Control":"no-store"}});
function permitted(endpoint: string) {
  try {
    const u=new URL(endpoint);
    const hosts=["fcm.googleapis.com","updates.push.services.mozilla.com","push.services.mozilla.com","web.push.apple.com"];
    return u.protocol==="https:"&&!u.port&&!u.username&&!u.password&&!u.hash&&hosts.includes(u.hostname)&&u.pathname.length>1;
  } catch {return false;}
}
async function sameSecret(a:string,b:string) {
  const [x,y]=await Promise.all([a,b].map(s=>crypto.subtle.digest("SHA-256",enc.encode(s))));
  const yy=new Uint8Array(y);return new Uint8Array(x).reduce((v,n,i)=>v|(n^yy[i]),0)===0;
}
Deno.serve(async req=>{
  if(req.method!=="POST")return reply({error:"method"},405);
  const job=env("RR_PUSH_JOB_SECRET");
  if(job.length<32||!await sameSecret(req.headers.get("x-rr-job-secret")||"",job))return reply({error:"unauthorized"},401);
  const origin=env("SUPABASE_URL"), service=env("SUPABASE_SERVICE_ROLE_KEY");
  const jwkText=env("RR_PUSH_VAPID_JWK"),subject=env("RR_PUSH_VAPID_SUBJECT");
  if(!origin||!service||!jwkText||!subject.startsWith("mailto:"))return reply({error:"not_configured"},503);
  try {
    const jwk=JSON.parse(jwkText);
    if(jwk.kty!=="EC"||jwk.crv!=="P-256"||!jwk.d||!jwk.x||!jwk.y)throw Error("key");
    const x=from64(jwk.x),y=from64(jwk.y);if(x.length!==32||y.length!==32)throw Error("key");
    const raw=new Uint8Array(65);raw[0]=4;raw.set(x,1);raw.set(y,33);
    const publicKey=b64(raw), key=await crypto.subtle.importKey("jwk",jwk,{name:"ECDSA",namedCurve:"P-256"},false,["sign"]);
    const db=async(path:string,method="POST",body?:unknown)=>{
      const r=await fetch(origin+"/rest/v1/"+path,{method,headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json",Prefer:"return=minimal"},body:body===undefined?undefined:JSON.stringify(body),redirect:"error",signal:AbortSignal.timeout(8000)});
      if(!r.ok)throw Error("database");
      const s=await r.text();return s?JSON.parse(s):null;
    };
    const rows=await db("rpc/rr_push_reservar_lote","POST",{});
    if(!Array.isArray(rows))throw Error("batch");
    let sent=0,failed=0;
    for(const row of rows){
      const id=String(row.evento_id),endpoint=String(row.endpoint);
      if(!/^\d+$/.test(id))continue;
      const filter="evento_id=eq."+id+"&endpoint=eq."+encodeURIComponent(endpoint);
      let state="falhou";
      try {
        if(permitted(endpoint)&&await db("rpc/rr_push_autorizado","POST",{p_evento:id,p_endpoint:endpoint})===true){
          const u=new URL(endpoint);
          const unsigned=json64({typ:"JWT",alg:"ES256"})+"."+json64({aud:u.origin,exp:Math.floor(Date.now()/1000)+3600,sub:subject});
          const sig=new Uint8Array(await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},key,enc.encode(unsigned)));
          const token=unsigned+"."+b64(sig);
          // Sem payload: o service worker exibe uma mensagem neutra.
          const r=await fetch(endpoint,{method:"POST",headers:{Authorization:"vapid t="+token+", k="+publicKey,TTL:"300",Urgency:"normal"},body:new Uint8Array(0),redirect:"error",signal:AbortSignal.timeout(5000)});
          if(r.ok){state="enviado";sent++;}
          else if(r.status===404||r.status===410){await db("rr_push_dispositivos?endpoint=eq."+encodeURIComponent(endpoint),"DELETE");failed++;continue;}
          await r.body?.cancel();
        }
      }catch{/* Não registrar endpoint, resposta ou segredo. */}
      if(state==="falhou")failed++;
      await db("rr_push_entregas?"+filter,"PATCH",{estado:state});
    }
    return reply({sent,failed});
  }catch{return reply({error:"dispatch_failed"},500);}
});
