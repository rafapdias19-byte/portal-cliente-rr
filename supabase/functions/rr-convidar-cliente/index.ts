import { createClient } from "npm:@supabase/supabase-js@2.95.3";
Deno.serve(async (req) => {
  const origin = Deno.env.get("RR_PORTAL_ORIGIN") || "";
  const allowed = req.headers.get("origin") === origin && origin.startsWith("https://");
  const headers = {
    "Access-Control-Allow-Origin": allowed ? origin : "null",
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin", "Content-Type": "application/json",
    "Cache-Control": "no-store",
  };
  const response = (status: number, body: object) => new Response(JSON.stringify(body), {status, headers});
  if (!allowed) return response(403, {ok:false});
  if (req.method === "OPTIONS") return new Response(null,{status:204,headers});
  if (req.method !== "POST") return response(405,{ok:false});
  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return response(401,{ok:false});
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const options = { auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false} };
    const caller = createClient(url,anon,{...options,global:{headers:{Authorization:authorization}}});
    const {data:{user},error:authError} = await caller.auth.getUser(authorization.slice(7));
    if (authError || !user) return response(401,{ok:false});
    const admin = await caller.rpc("rr_admin");
    if (admin.error || admin.data !== true) return response(403,{ok:false});
    const {empresa,nome,email} = await req.json();
    if (typeof empresa !== "string" || typeof nome !== "string" || typeof email !== "string") return response(400,{ok:false});
    const normalized = email.trim().toLowerCase();
    const prepared = await caller.rpc("rr_convite_preparar",{p_empresa:empresa,p_nome:nome,p_email:normalized});
    if (prepared.error || !prepared.data) return response(400,{ok:false,stage:"prepare"});
    const account = await caller.rpc("rr_convite_conta",{p_id:prepared.data});
    if (account.error) return response(400,{ok:false,stage:"account"});
    const privileged = createClient(url,service,options);
    const redirectTo = origin + "/";
    let result;
    if (account.data === "confirmada") {
      result = await privileged.auth.resetPasswordForEmail(normalized,{redirectTo: origin + '/index.html'});
    } else if (account.data === "nova" || account.data === "nao_confirmada") {
      result = await privileged.auth.admin.inviteUserByEmail(normalized,{redirectTo});
      // The address may have been confirmed between the lookup and the invite.
      // Never retry a different email action for arbitrary SMTP or rate-limit errors.
      if (result.error?.code === "email_exists" || result.error?.code === "user_already_exists") {
        const current = await caller.rpc("rr_convite_conta",{p_id:prepared.data});
        if (!current.error && current.data === "confirmada") {
          result = await privileged.auth.resetPasswordForEmail(normalized,{redirectTo: origin + '/index.html'});
        }
      }
    } else {
      return response(400,{ok:false,stage:"account"});
    }
    if (result.error) return response(502,{ok:false,stage:"email",pending:true});
    return response(200,{ok:true});
  } catch {
    return response(500,{ok:false});
  }
});
