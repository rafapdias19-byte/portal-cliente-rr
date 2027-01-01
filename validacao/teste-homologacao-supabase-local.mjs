// Executar exclusivamente em runner descartável com Supabase iniciado em diretório novo.
import assert from 'node:assert/strict';
import {readFile,mkdtemp,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createHmac,createDecipheriv,scryptSync,createHash,randomBytes} from 'node:crypto';
import {execFileSync} from 'node:child_process';
import {backupLocal} from './rr-backup-supabase-local.mjs';
const base='http://127.0.0.1:54321';
const db='postgresql://postgres:postgres@127.0.0.1:54322/postgres';
const status=JSON.parse(await readFile(process.env.RR_LOCAL_STATUS,'utf8'));
assert.equal(status.API_URL,base);
assert.equal(status.DB_URL,db);
const key=status.ANON_KEY,service=status.SERVICE_ROLE_KEY;
assert.ok(key&&service);
const id='00000000-0000-4000-8000-000000000002',real='00000000-0000-4000-8000-000000000003';
const nome='RR Empresa Fictícia',path=id+'/documento.txt',bytes=Buffer.from('Documento exclusivamente fictício');
const password=randomBytes(24).toString('hex')+'Aa1!';
const senha=randomBytes(32).toString('hex');
function sql(input){execFileSync('psql',['-X',db,'-v','ON_ERROR_STOP=1','-q'],{input,stdio:['pipe','ignore','pipe']});}
async function api(p,{method='GET',token=key,apiKey=key,body,raw=false,expected}={}){
 const r=await fetch(base+p,{method,redirect:'error',headers:{apikey:apiKey,Authorization:'Bearer '+token,...(body!==undefined?{'Content-Type':raw?'text/plain':'application/json'}:{})},body:body===undefined?undefined:raw?body:JSON.stringify(body),signal:AbortSignal.timeout(30000)});
 if(expected!==undefined){assert.ok(expected.includes(r.status),'Status inesperado '+r.status);return;}
 if(!r.ok){
  const detail=await r.json().catch(()=>null);
  const code=typeof detail?.code==='string'?detail.code:undefined;
  const error=new Error('API local falhou: '+p.split('?')[0]+' '+r.status+(code?' '+code:''));
  error.status=r.status;error.code=code;error.apiMessage=detail?.message;
  throw error;
 }
 return raw?Buffer.from(await r.arrayBuffer()):r.status===204?null:r.json();
}
// Nunca considerar erro de transporte, cache ou outra exceção como bloqueio autorizado.
async function rejeicaoRpc(action,status,code,message){
 await assert.rejects(action,e=>e.status===status&&e.code===code&&e.apiMessage===message);
}
// O NOTIFY é assíncrono. Repetir apenas sondagens não destrutivas e apenas PGRST202.
async function aguardarRpc(probe){
 const deadline=Date.now()+15000;
 for(;;){
  try{return await probe();}
  catch(e){
   if(e.status!==404||e.code!=='PGRST202'||Date.now()>=deadline)throw e;
   await new Promise(resolve=>setTimeout(resolve,250));
  }
 }
}
async function account(email){
 const user=await api('/auth/v1/admin/users',{method:'POST',token:service,apiKey:service,body:{email,password,email_confirm:true}});
 const session=await api('/auth/v1/token?grant_type=password',{method:'POST',body:{email,password}});
 assert.match(user.id,/^[0-9a-f-]{36}$/);
 return {id:user.id,token:session.access_token};
}
function totp(secret){
 const alphabet='ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';let acc=0,bits=0;const out=[];
 for(const c of secret.toUpperCase().replace(/=+$/,'')){const n=alphabet.indexOf(c);assert.ok(n>=0);acc=(acc<<5)|n;bits+=5;if(bits>=8){bits-=8;out.push((acc>>bits)&255);}}
 const counter=Buffer.alloc(8);counter.writeBigUInt64BE(BigInt(Math.floor(Date.now()/30000)));
 const h=createHmac('sha1',Buffer.from(out)).update(counter).digest();const off=h[h.length-1]&15;
 return String((h.readUInt32BE(off)&0x7fffffff)%1000000).padStart(6,'0');
}
async function mfa(token){
 const factor=await api('/auth/v1/factors',{method:'POST',token,body:{factor_type:'totp',friendly_name:'RR CI local'}});
 const challenge=await api('/auth/v1/factors/'+factor.id+'/challenge',{method:'POST',token,body:{}});
 const verified=await api('/auth/v1/factors/'+factor.id+'/verify',{method:'POST',token,body:{challenge_id:challenge.id,code:totp(factor.totp.secret)}});
 assert.equal(JSON.parse(Buffer.from(verified.access_token.split('.')[1],'base64url')).aal,'aal2');
 return verified.access_token;
}
const tables=['rr_comunicados','rr_convites','rr_documentos','rr_dre','rr_mensagens_clientes','rr_notificacoes_leituras','rr_obrigacoes','rr_orcamentos','rr_planejamentos_tributarios','rr_vinculos'];
// Não importar dump nem configuração do portal. Esquema mínimo local.
sql("do $guard$ begin if to_regclass('public.rr_empresas') is not null then raise exception 'Banco deve ser novo'; end if; end $guard$;");
const admin=await account('admin-rr-ci@example.test'),cliente=await account('cliente-rr-ci@example.test');
sql(`
create schema rr_ci_private;
revoke all on schema rr_ci_private from public,anon,authenticated;
create table rr_ci_private.admins(user_id uuid primary key);
insert into rr_ci_private.admins values ('${admin.id}');
create function public.rr_admin() returns boolean language sql stable security definer set search_path='' as $$ select auth.uid() is not null and auth.jwt()->>'aal'='aal2' and exists(select 1 from rr_ci_private.admins where user_id=auth.uid()) $$;
revoke all on function public.rr_admin() from public,anon;
grant execute on function public.rr_admin() to authenticated;
create table public.rr_empresas(id uuid primary key,nome text,cnpj text,ambiente_teste boolean);
insert into public.rr_empresas values ('${id}','${nome}',null,true),('${real}','Empresa real fictícia','12345678901234',false);
${tables.map(t=>'create table public.'+t+'(id uuid primary key,empresa_id uuid references public.rr_empresas(id),arquivo_path text,conteudo text);').join('\n')}
${['rr_empresas',...tables].map(t=>'alter table public.'+t+' enable row level security; revoke all on public.'+t+' from anon,authenticated; grant select on public.'+t+' to authenticated; create policy rr_ci_read on public.'+t+' for select to authenticated using (public.rr_admin());').join('\n')}
insert into public.rr_documentos values ('00000000-0000-4000-8000-000000000010','${id}','${path}','Documento teste');
insert into public.rr_obrigacoes values ('00000000-0000-4000-8000-000000000011','${id}',null,'Obrigação teste');
insert into public.rr_documentos values ('00000000-0000-4000-8000-000000000012','${real}','${real}/outro.txt','Outro documento');
create policy rr_ci_storage_read on storage.objects for select to authenticated using(bucket_id='rr-documentos' and public.rr_admin());
notify pgrst,'reload schema';
`);
sql(await readFile(new URL('./rr-exclusao-teste-diagnostico-proposta.sql',import.meta.url),'utf8'));
await api('/storage/v1/bucket',{method:'POST',token:service,apiKey:service,body:{id:'rr-documentos',name:'rr-documentos',public:false}});
for(const p of [path,real+'/outro.txt'])await api('/storage/v1/object/rr-documentos/'+p,{method:'POST',token:service,apiKey:service,body:bytes,raw:true});
const a2=await mfa(admin.token),c2=await mfa(cliente.token);
const dir=await mkdtemp(join(tmpdir(),'rr-ci-local-'));
try{
 const destino=join(dir,'rr.rrbackup'),opts={url:base,key,id,nome,senha,destino};
 for(const token of [admin.token,cliente.token,c2])await assert.rejects(backupLocal({...opts,jwt:token}));
 await assert.rejects(backupLocal({...opts,jwt:a2,id:real,nome:'Empresa real fictícia'}));
 console.log('OK: Auth real, MFA AAL1 recusado, cliente AAL2 recusado e cadastro real fictício bloqueado');
 const result=await backupLocal({...opts,jwt:a2});
 assert.equal(result.registros,2);assert.equal(result.arquivos,1);
 const saved=await readFile(destino);assert.equal(result.sha256,createHash('sha256').update(saved).digest('hex'));
 const e=JSON.parse(saved),d=createDecipheriv('aes-256-gcm',scryptSync(senha,Buffer.from(e.salt,'hex'),32),Buffer.from(e.iv,'hex'));
 d.setAuthTag(Buffer.from(e.tag,'hex'));
 const restored=JSON.parse(Buffer.concat([d.update(Buffer.from(e.ciphertext,'base64')),d.final()]));
 assert.equal(restored.empresa.id,id);assert.equal(restored.registros.rr_obrigacoes.length,1);assert.equal(restored.registros.rr_documentos.length,1);
 assert.deepEqual(Buffer.from(restored.arquivos[0].base64,'base64'),bytes);
 assert.equal(restored.arquivos[0].sha256,createHash('sha256').update(bytes).digest('hex'));
 await assert.rejects(backupLocal({...opts,jwt:a2}),/EEXIST/);
 console.log('OK: backup via PostgREST e Storage reais, recuperação de registros e bytes, hash e não sobrescrita');
 const other=await api('/rest/v1/rr_empresas?id=eq.'+real,{token:a2});assert.equal(other.length,1);
 assert.deepEqual(await api('/storage/v1/object/authenticated/rr-documentos/'+real+'/outro.txt',{token:a2,raw:true}),bytes);
 console.log('OK: cadastro e arquivo da outra empresa fictícia preservados; nenhuma exclusão executada');

// Exclusão efetiva exclusivamente de fixture local. Não implantar estas RPCs em produção.
sql(`
create table rr_ci_private.exclusoes(id uuid primary key, operador uuid not null, sha256 text not null, motivo text not null);
revoke all on rr_ci_private.exclusoes from public,anon,authenticated;
create policy rr_ci_storage_delete on storage.objects for delete to authenticated
 using(bucket_id='rr-documentos' and name='00000000-0000-4000-8000-000000000002/documento.txt' and public.rr_admin());
create policy rr_ci_storage_restore on storage.objects for insert to authenticated
 with check(bucket_id='rr-documentos' and name='00000000-0000-4000-8000-000000000002/documento.txt' and public.rr_admin());
create function public.rr_ci_excluir_ficticia(p_id uuid,p_nome text,p_motivo text,p_confirmado boolean,p_sha text,p_snapshot jsonb,p_falha boolean default false)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare v public.rr_empresas%rowtype; t text; atual jsonb; n bigint; total bigint:=0;
begin
 if auth.uid() is null or public.rr_admin() is distinct from true then raise exception 'Acesso negado' using errcode='42501'; end if;
 if p_id is distinct from '00000000-0000-4000-8000-000000000002'::uuid or p_nome is distinct from 'RR Empresa Fictícia' or p_confirmado is distinct from true or p_motivo is null or length(trim(p_motivo)) not between 3 and 500 or p_sha is null or p_sha !~ '^[0-9a-f]{64}$' then
   raise exception 'Fixture ou confirmação inelegível' using errcode='22023';
 end if;
 lock table public.rr_empresas in share row exclusive mode;
 select * into v from public.rr_empresas where id=p_id for update;
 if not found or v.ambiente_teste is distinct from true or v.cnpj is not null or v.nome is distinct from p_nome or to_jsonb(v) is distinct from p_snapshot->'empresa' then raise exception 'Cadastro divergente' using errcode='22023'; end if;
 foreach t in array array['rr_comunicados','rr_convites','rr_documentos','rr_dre','rr_mensagens_clientes','rr_notificacoes_leituras','rr_obrigacoes','rr_orcamentos','rr_planejamentos_tributarios','rr_vinculos'] loop
  execute format('lock table public.%I in share row exclusive mode',t);
  execute format('select coalesce(jsonb_agg(to_jsonb(x) order by x.id),''[]''::jsonb) from public.%I x where empresa_id=$1',t) into atual using p_id;
  if atual is distinct from p_snapshot->'registros'->t then raise exception 'Dados divergentes' using errcode='22023'; end if;
  if t in ('rr_convites','rr_vinculos') and jsonb_array_length(atual)>0 then raise exception 'Vínculos protegidos'; end if;
 end loop;
 if exists(select 1 from storage.objects where bucket_id='rr-documentos' and split_part(name,'/',1)=p_id::text) then raise exception 'Arquivos ainda vinculados'; end if;
 foreach t in array array['rr_comunicados','rr_convites','rr_documentos','rr_dre','rr_mensagens_clientes','rr_notificacoes_leituras','rr_obrigacoes','rr_orcamentos','rr_planejamentos_tributarios','rr_vinculos'] loop
  execute format('delete from public.%I where empresa_id=$1',t) using p_id;
  get diagnostics n=row_count; total:=total+n;
 end loop;
 if p_falha then raise exception 'Falha intencional de homologação'; end if;
 delete from public.rr_empresas where id=p_id;
 insert into rr_ci_private.exclusoes(id,operador,sha256,motivo) values(p_id,auth.uid(),p_sha,trim(p_motivo));
 return jsonb_build_object('excluida',true,'registros',total);
end
$fn$;
revoke all on function public.rr_ci_excluir_ficticia(uuid,text,text,boolean,text,jsonb,boolean) from public,anon,authenticated;
grant execute on function public.rr_ci_excluir_ficticia(uuid,text,text,boolean,text,jsonb,boolean) to authenticated;
create function public.rr_ci_auditoria() returns jsonb language sql stable security definer set search_path='' as $fn$ select case when public.rr_admin() then coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb) else null end from rr_ci_private.exclusoes x $fn$;
revoke all on function public.rr_ci_auditoria() from public,anon,authenticated;
grant execute on function public.rr_ci_auditoria() to authenticated;
notify pgrst,'reload schema';
`);
const endpoint='/rest/v1/rpc/rr_ci_excluir_ficticia';
const fileEndpoint='/storage/v1/object/rr-documentos/'+path;
const readEndpoint='/storage/v1/object/authenticated/rr-documentos/'+path;
const payload={p_id:id,p_nome:nome,p_motivo:'Limpeza de fixture CI',p_confirmado:true,p_sha:result.sha256,p_snapshot:restored,p_falha:false};
const rpc=(token,body=payload)=>api(endpoint,{method:'POST',token,body});
const auditoria=()=>api('/rest/v1/rpc/rr_ci_auditoria',{method:'POST',token:a2,body:{}});
assert.deepEqual(await aguardarRpc(auditoria),[]);
// Sondar a RPC de exclusão com confirmação falsa: nunca repetir uma exclusão válida.
await rejeicaoRpc(()=>aguardarRpc(()=>rpc(a2,{...payload,p_confirmado:false})),400,'22023','Fixture ou confirmação inelegível');
console.log('OK: RPCs de auditoria e exclusão disponíveis no cache PostgREST');
for(const token of [admin.token,cliente.token,c2])await rejeicaoRpc(()=>rpc(token),403,'42501','Acesso negado');
await rejeicaoRpc(()=>rpc(a2,{...payload,p_id:real}),400,'22023','Fixture ou confirmação inelegível');
await rejeicaoRpc(()=>rpc(a2,{...payload,p_confirmado:false}),400,'22023','Fixture ou confirmação inelegível');
await rejeicaoRpc(()=>rpc(a2,{...payload,p_sha:''}),400,'22023','Fixture ou confirmação inelegível');
await rejeicaoRpc(()=>rpc(a2),400,'P0001','Arquivos ainda vinculados');
assert.deepEqual(await api(readEndpoint,{token:a2,raw:true}),bytes);
assert.equal((await auditoria()).length,0);
console.log('OK: exclusão bloqueada sem MFA/admin, confirmação, hash, para outro cadastro e com arquivo vinculado');
async function verificarBackup(){
 const b=await readFile(destino);
 assert.equal(createHash('sha256').update(b).digest('hex'),result.sha256);
 const env=JSON.parse(b),dec=createDecipheriv('aes-256-gcm',scryptSync(senha,Buffer.from(env.salt,'hex'),32),Buffer.from(env.iv,'hex'));
 dec.setAuthTag(Buffer.from(env.tag,'hex'));
 assert.deepEqual(JSON.parse(Buffer.concat([dec.update(Buffer.from(env.ciphertext,'base64')),dec.final()])),restored);
 assert.deepEqual(await api(readEndpoint,{token:a2,raw:true}),Buffer.from(restored.arquivos[0].base64,'base64'));
}
async function removerArquivo(){
 await verificarBackup();
 await api(fileEndpoint,{method:'DELETE',token:a2});
}
async function verificarPreservacao(){
 assert.equal((await api('/rest/v1/rr_empresas?id=eq.'+real,{token:a2})).length,1);
 assert.equal((await api('/rest/v1/rr_documentos?empresa_id=eq.'+real,{token:a2})).length,1);
 assert.deepEqual(await api('/storage/v1/object/authenticated/rr-documentos/'+real+'/outro.txt',{token:a2,raw:true}),bytes);
}
await removerArquivo();
await rejeicaoRpc(()=>rpc(a2,{...payload,p_falha:true}),400,'P0001','Falha intencional de homologação');
assert.equal((await api('/rest/v1/rr_empresas?id=eq.'+id,{token:a2})).length,1);
assert.equal((await api('/rest/v1/rr_documentos?empresa_id=eq.'+id,{token:a2})).length,1);
assert.equal((await api('/rest/v1/rr_obrigacoes?empresa_id=eq.'+id,{token:a2})).length,1);
assert.equal((await auditoria()).length,0);
await api(fileEndpoint,{method:'POST',token:a2,body:Buffer.from(restored.arquivos[0].base64,'base64'),raw:true});
await verificarBackup();
await verificarPreservacao();
console.log('OK: falha intencional reverteu a transação e arquivo foi restaurado via Storage API');

await removerArquivo();
const deleted=await rpc(a2);
assert.deepEqual(deleted,{excluida:true,registros:2});
assert.equal((await api('/rest/v1/rr_empresas?id=eq.'+id,{token:a2})).length,0);
for(const t of tables)assert.equal((await api('/rest/v1/'+t+'?empresa_id=eq.'+id,{token:a2})).length,0);
await assert.rejects(api(readEndpoint,{token:a2,raw:true}));
const audit=await auditoria();
assert.equal(audit.length,1);assert.equal(audit[0].id,id);assert.equal(audit[0].operador,admin.id);assert.equal(audit[0].sha256,result.sha256);assert.equal(audit[0].motivo,payload.p_motivo);
await rejeicaoRpc(()=>rpc(a2),400,'22023','Cadastro divergente');
assert.deepEqual(await auditoria(),audit);
await verificarPreservacao();
assert.equal(createHash('sha256').update(await readFile(destino)).digest('hex'),result.sha256);
console.log('OK: exclusão efetiva da fixture e arquivo, auditoria única, backup preservado e outra empresa intacta');

}finally{await rm(dir,{recursive:true,force:true});}
