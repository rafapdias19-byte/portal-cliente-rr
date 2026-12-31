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
 assert.ok(r.ok,'API local falhou: '+p.split('?')[0]+' '+r.status);
 return raw?Buffer.from(await r.arrayBuffer()):r.status===204?null:r.json();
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
}finally{await rm(dir,{recursive:true,force:true});}
