\set ON_ERROR_STOP on
-- Somente fixtures: proibido usar banco existente ou remoto.
do $$ begin
 if current_database()<>'rr_atividade_privada_local' or to_regclass('public.rr_empresas') is not null or to_regnamespace('auth') is not null then
 raise exception 'Banco descartavel obrigatorio'; end if;
end $$;
do $$ begin
 if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
 if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
 if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema auth;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create function auth.jwt() returns jsonb language sql stable as $$select jsonb_build_object('aal',current_setting('request.jwt.claim.aal',true))$$;
grant usage on schema auth to authenticated,anon;
create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,encrypted_password text);
create table public.rr_admins(user_id uuid primary key references auth.users(id));
create table public.rr_empresas(id uuid primary key);
create table public.rr_vinculos(user_id uuid references auth.users(id),empresa_id uuid references public.rr_empresas(id),primary key(user_id,empresa_id));
create table public.rr_documentos(id uuid primary key default gen_random_uuid(),empresa_id uuid references public.rr_empresas(id),status text);
create table public.rr_comunicados(id uuid primary key default gen_random_uuid(),empresa_id uuid references public.rr_empresas(id));
create table public.rr_obrigacoes(id uuid primary key default gen_random_uuid(),empresa_id uuid references public.rr_empresas(id),status text,vencimento date,data_pagamento date,pagamento_informado date);
create function public.rr_admin() returns boolean language sql stable security definer set search_path='' as $$select coalesce(auth.jwt()->>'aal'='aal2',false) and exists(select 1 from public.rr_admins where user_id=auth.uid())$$;
alter table public.rr_empresas enable row level security;
alter table public.rr_vinculos enable row level security;
grant select on public.rr_empresas,public.rr_vinculos,public.rr_admins to authenticated;
grant select on public.rr_empresas,public.rr_vinculos,public.rr_obrigacoes to service_role;
\ir rr-gestao-empresas-atividade-proposta.sql
create policy empresa_read on public.rr_empresas for select to authenticated using(public.rr_acesso(id::text));
create policy vinculo_read on public.rr_vinculos for select to authenticated using(user_id=auth.uid() or public.rr_admin());
\ir rr-push-dispositivos.sql
\ir ../supabase/rr-login-convites-validacao.sql
\ir rr-push-fila.sql
-- Verificar também que as propostas de atualização podem substituir funções existentes.
-- Reproduzir a arquitetura encontrada na produção (wrappers invoker + funções privadas).
create schema rr_convites_priv;
revoke all on schema rr_convites_priv from public,anon,authenticated;
grant usage on schema rr_convites_priv to authenticated;
alter function public.rr_convite_preparar(uuid,text,text) set schema rr_convites_priv;
alter function public.rr_convite_conta(uuid) set schema rr_convites_priv;
alter function public.rr_convite_aceitar() set schema rr_convites_priv;
alter function public.rr_convite_revogar(uuid,uuid) set schema rr_convites_priv;
create function public.rr_convite_preparar(p_empresa uuid,p_nome text,p_email text) returns uuid language sql set search_path='' as $wrapper$select rr_convites_priv.rr_convite_preparar(p_empresa,p_nome,p_email)$wrapper$;
create function public.rr_convite_conta(p_id uuid) returns text language sql set search_path='' as $wrapper$select rr_convites_priv.rr_convite_conta(p_id)$wrapper$;
create function public.rr_convite_aceitar() returns integer language sql set search_path='' as $wrapper$select rr_convites_priv.rr_convite_aceitar()$wrapper$;
create function public.rr_convite_revogar(p_id uuid,p_empresa uuid) returns boolean language sql set search_path='' as $wrapper$select rr_convites_priv.rr_convite_revogar(p_id,p_empresa)$wrapper$;
revoke all on function public.rr_convite_preparar(uuid,text,text),public.rr_convite_conta(uuid),public.rr_convite_aceitar(),public.rr_convite_revogar(uuid,uuid) from public,anon,authenticated;
grant execute on function public.rr_convite_preparar(uuid,text,text),public.rr_convite_conta(uuid),public.rr_convite_aceitar(),public.rr_convite_revogar(uuid,uuid) to authenticated,service_role;
\ir rr-atividade-convites-privados-proposta.sql
do $checks$ begin
 if (select prosecdef from pg_proc where oid='public.rr_convite_aceitar()'::regprocedure) then raise exception 'Wrapper elevado'; end if;
 if not (select prosecdef from pg_proc where oid='rr_convites_priv.rr_convite_aceitar()'::regprocedure) then raise exception 'Implementacao privada incorreta'; end if;
 if has_function_privilege('anon','public.rr_convite_aceitar()','execute') or has_function_privilege('anon','rr_convites_priv.rr_convite_aceitar()','execute') then raise exception 'Anon autorizado'; end if;
end $checks$;
\ir rr-atividade-push-atualizacao-proposta.sql
insert into auth.users values
 ('00000000-0000-0000-0000-000000000001','admin@example.invalid',now(),'fixture'),
 ('00000000-0000-0000-0000-000000000002','novo@example.invalid',now(),'fixture'),
 ('00000000-0000-0000-0000-000000000003','cliente@example.invalid',now(),'fixture');
insert into public.rr_admins values('00000000-0000-0000-0000-000000000001');
insert into public.rr_empresas(id) values('10000000-0000-0000-0000-000000000001'),('10000000-0000-0000-0000-000000000002');
insert into public.rr_vinculos values('00000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000001'),('00000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000002');
insert into public.rr_push_dispositivos(endpoint,user_id,p256dh,auth,criado_em) values('https://example.invalid/fixture','00000000-0000-0000-0000-000000000003',repeat('A',87),repeat('B',22),now()-interval '1 hour');
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_convite_preparar('10000000-0000-0000-0000-000000000001','Novo','novo@example.invalid');
select public.rr_convite_preparar('10000000-0000-0000-0000-000000000002','Novo','novo@example.invalid');
reset role;
insert into public.rr_comunicados(empresa_id) values('10000000-0000-0000-0000-000000000001');
set role service_role;
select * from public.rr_push_reservar_lote();
do $$ begin if not public.rr_push_autorizado(1,'https://example.invalid/fixture') then raise exception 'Evento ativo inicial nao autorizado'; end if; end $$;
reset role;
set role authenticated;
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Teste inativacao');
do $$ begin
 begin perform public.rr_convite_preparar('10000000-0000-0000-0000-000000000001','Novo','novo@example.invalid');
 raise exception 'Convite inativo aceito'; exception when sqlstate 'P0001' then
 if sqlerrm<>'Empresa invalida ou inativa' then raise; end if; end;
 begin perform public.rr_convite_conta((select id from public.rr_convites where empresa_id='10000000-0000-0000-0000-000000000001'));
 raise exception 'Consulta convite inativo aceita'; exception when sqlstate 'P0001' then
 if sqlerrm<>'Convite invalido' then raise; end if; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 if public.rr_convite_aceitar()<>1 then raise exception 'Somente convite da empresa ativa deve ser aceito'; end if;
 if exists(select 1 from public.rr_vinculos where empresa_id='10000000-0000-0000-0000-000000000001') then raise exception 'Vinculo inativo visivel'; end if;
end $$;
reset role;
insert into public.rr_comunicados(empresa_id) values('10000000-0000-0000-0000-000000000001'),('10000000-0000-0000-0000-000000000002');
insert into public.rr_obrigacoes(empresa_id,status,vencimento) values('10000000-0000-0000-0000-000000000001','Pendente',(now() at time zone 'America/Sao_Paulo')::date);
set role service_role;
do $$ begin
 if public.rr_push_autorizado(1,'https://example.invalid/fixture') then raise exception 'Push reservado de inativa autorizado'; end if;
 if (select count(*) from public.rr_push_reservar_lote())<>1 then raise exception 'Fila nao isolou empresa ativa'; end if;
 if (select count(*) from public.rr_push_eventos where empresa_id='10000000-0000-0000-0000-000000000001')<>1 then raise exception 'Evento novo criado para inativa'; end if;
end $$;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',false,true,'Teste reativacao');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin if public.rr_convite_aceitar()<>0 then raise exception 'Convite antigo reviveu'; end if; end $$;
reset role;
set role service_role;
do $$ begin if public.rr_push_autorizado(1,'https://example.invalid/fixture') then raise exception 'Evento antigo reviveu'; end if; end $$;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_convite_preparar('10000000-0000-0000-0000-000000000001','Novo','novo@example.invalid');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin if public.rr_convite_aceitar()<>1 then raise exception 'Novo convite apos reativacao falhou'; end if; end $$;
reset role;
insert into public.rr_comunicados(empresa_id) values('10000000-0000-0000-0000-000000000001');
set role service_role;
do $$ begin if not exists(select 1 from public.rr_push_reservar_lote()) then raise exception 'Novo evento apos reativacao falhou'; end if; end $$;
reset role;
do $$ begin
 if (select count(*) from public.rr_vinculos)<>4 then raise exception 'Vinculos nao preservados'; end if;
 if (select count(*) from rr_gestao_privada.empresas_atividade_auditoria)<>2 then raise exception 'Auditoria incompleta'; end if;
end $$;
\echo OK: convites, fila, eventos antigos, isolamento, reativacao e historico ficticios.

\echo OK: arquitetura privada, wrappers invoker e grants preservados; testes de atividade repetidos.
