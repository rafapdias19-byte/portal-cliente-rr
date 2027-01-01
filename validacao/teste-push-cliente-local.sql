\set ON_ERROR_STOP on
do $$ begin
 if current_database() <> 'rr_push_cliente_local' or to_regnamespace('auth') is not null or to_regclass('public.rr_empresas') is not null then
 raise exception 'Banco descartavel obrigatorio'; end if;
end $$;
do $$ begin
 if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
 if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
 if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema auth;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create function auth.jwt() returns jsonb language sql stable as $$select jsonb_build_object('aal',current_setting('request.jwt.claim.aal',true),'is_anonymous',coalesce(nullif(current_setting('request.jwt.claim.is_anonymous',true),''),'false')::boolean)$$;
grant usage on schema auth to authenticated,anon;
create table auth.users(id uuid primary key);
create table public.rr_admins(user_id uuid primary key references auth.users(id));
create table public.rr_empresas(id uuid primary key);
create table public.rr_vinculos(user_id uuid references auth.users(id),empresa_id uuid references public.rr_empresas(id),primary key(user_id,empresa_id));
create function public.rr_admin() returns boolean language sql stable security definer set search_path='' as $$select coalesce(auth.jwt()->>'aal'='aal2',false) and exists(select 1 from public.rr_admins where user_id=auth.uid())$$;
create function public.rr_acesso(empresa text) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.rr_empresas e where e.id::text=empresa and (public.rr_admin() or exists(select 1 from public.rr_vinculos v where v.empresa_id=e.id and v.user_id=auth.uid())))$$;
alter table public.rr_admins enable row level security;
alter table public.rr_empresas enable row level security;
alter table public.rr_vinculos enable row level security;
grant select on public.rr_empresas,public.rr_vinculos,public.rr_admins to authenticated;
create policy admin_self on public.rr_admins for select to authenticated using(user_id=auth.uid());
create policy empresa_read on public.rr_empresas for select to authenticated using(public.rr_acesso(id::text));
create policy vinculo_read on public.rr_vinculos for select to authenticated using(user_id=auth.uid() or public.rr_admin());
\ir rr-push-dispositivos.sql
insert into auth.users values ('00000000-0000-0000-0000-000000000001'),('00000000-0000-0000-0000-000000000002'),('00000000-0000-0000-0000-000000000003'),('00000000-0000-0000-0000-000000000004');
insert into rr_admins values ('00000000-0000-0000-0000-000000000004');
insert into rr_empresas values ('10000000-0000-0000-0000-000000000001'),('10000000-0000-0000-0000-000000000002');
insert into rr_vinculos values ('00000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001'),('00000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000002'),('00000000-0000-0000-0000-000000000004','10000000-0000-0000-0000-000000000001');
create function public.test_push(p_endpoint text,p_user uuid) returns void language sql security invoker as $$insert into public.rr_push_dispositivos(endpoint,user_id,p256dh,auth) values(p_endpoint,p_user,repeat('A',87),repeat('B',22)) on conflict(endpoint) do update set p256dh=excluded.p256dh,auth=excluded.auth,user_id=excluded.user_id,atualizado_em=now()$$;
create function public.test_denied(p_endpoint text,p_user uuid) returns void language plpgsql security invoker as $$begin perform public.test_push(p_endpoint,p_user); raise exception 'Operacao indevidamente permitida'; exception when insufficient_privilege then null; end$$;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal1',false);
select public.test_denied('https://example.invalid/a',auth.uid());
reset role;
\ir rr-gestao-alertas-proposta.sql
set role authenticated;
select public.test_push('https://example.invalid/a',auth.uid());
select public.test_push('https://example.invalid/a',auth.uid());
select public.test_denied('https://example.invalid/forged','00000000-0000-0000-0000-000000000002');
select set_config('request.jwt.claim.is_anonymous','true',false);
select public.test_denied('https://example.invalid/anonymous',auth.uid());
select set_config('request.jwt.claim.is_anonymous','false',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select public.test_denied('https://example.invalid/a',auth.uid());
do $$ begin if exists(select 1 from rr_push_dispositivos where endpoint='https://example.invalid/a') then raise exception 'Vazamento'; end if; end $$;
select public.test_push('https://example.invalid/b',auth.uid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false);
select public.test_denied('https://example.invalid/unlinked',auth.uid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',false);
select public.test_denied('https://example.invalid/admin',auth.uid());
do $$ begin if public.rr_admin() then raise exception 'MFA administrativo contornado'; end if; end $$;
select set_config('request.jwt.claim.aal','aal2',false);
do $$ begin if not public.rr_admin() then raise exception 'MFA administrativo quebrado'; end if; end $$;
select public.test_denied('https://example.invalid/admin',auth.uid());
reset role;
set role anon;
select set_config('request.jwt.claim.sub','',false);
select public.test_denied('https://example.invalid/no-login',null);
reset role;
\ir rr-gestao-empresas-atividade-proposta.sql
update rr_empresas set ativa=false where id='10000000-0000-0000-0000-000000000001';
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal1',false);
select public.test_denied('https://example.invalid/inactive',auth.uid());
select public.test_denied('https://example.invalid/a',auth.uid());
delete from rr_push_dispositivos where endpoint='https://example.invalid/a';
do $$ begin if exists(select 1 from rr_push_dispositivos where endpoint='https://example.invalid/a') then raise exception 'Desativacao falhou'; end if; end $$;
reset role;
update rr_empresas set ativa=true where id='10000000-0000-0000-0000-000000000001';
set role authenticated;
select public.test_push('https://example.invalid/a',auth.uid());
reset role;
delete from rr_vinculos where user_id='00000000-0000-0000-0000-000000000001';
set role authenticated;
select public.test_denied('https://example.invalid/removed',auth.uid());
reset role;
do $$ begin if (select count(*) from rr_push_dispositivos)<>2 then raise exception 'Duplicidade ou perda de dispositivo'; end if; end $$;
\echo OK: AAL1, upsert, isolamento, anonimo, admin MFA, inativacao, reativacao, desvinculo e desativacao.
