-- Banco descartável PostgreSQL, sem dados reais. Executar apenas com psql
-- em uma instância nova de homologação, com ON_ERROR_STOP=1.
-- Não executar no Supabase oficial.
\set ON_ERROR_STOP on
do $rr_guard$
begin
 if current_database() <> 'rr_diagnostico_teste_local'
 or to_regclass('public.rr_empresas') is not null
 or to_regnamespace('auth') is not null
 or to_regnamespace('storage') is not null then
  raise exception 'Use somente banco novo descartável rr_diagnostico_teste_local';
 end if;
 if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
 if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end $rr_guard$;
create schema auth;
create schema storage;
create function auth.uid() returns uuid language sql stable as
$$ select nullif(current_setting('rr.mock_uid',true),'')::uuid $$;
create function auth.jwt() returns jsonb language sql stable as
$$ select jsonb_build_object('aal',current_setting('rr.mock_aal',true)) $$;
create function public.rr_admin() returns boolean language sql stable as
$$ select coalesce(current_setting('rr.mock_admin',true)='yes',false) $$;
create table public.rr_empresas(id uuid primary key,nome text not null,cnpj text,ambiente_teste boolean not null default false);
create table public.rr_documentos(id bigint generated always as identity primary key,empresa_id uuid references public.rr_empresas(id) on delete cascade);
create table storage.objects(bucket_id text,name text);
insert into public.rr_empresas values
('00000000-0000-4000-8000-000000000001','Teste vazio',null,true),
('00000000-0000-4000-8000-000000000002','Teste com dados',null,true),
('00000000-0000-4000-8000-000000000003','Empresa fictícia real','12345678901234',false),
('00000000-0000-4000-8000-000000000004','Não marcada',null,false),
('00000000-0000-4000-8000-000000000005','Teste com CNPJ','00000000000000',true);
insert into public.rr_documentos(empresa_id) values
('00000000-0000-4000-8000-000000000002'),('00000000-0000-4000-8000-000000000003');
insert into storage.objects values
('rr-documentos','00000000-0000-4000-8000-000000000002/a.pdf'),
('rr-documentos','00000000-0000-4000-8000-000000000003/b.pdf'),
('outro-bucket','00000000-0000-4000-8000-000000000002/c.pdf');
\ir rr-exclusao-teste-diagnostico-proposta.sql
grant usage on schema public,auth to authenticated;
set role authenticated;
select set_config('rr.mock_uid','00000000-0000-4000-8000-000000000010',false);
select set_config('rr.mock_aal','aal2',false);
select set_config('rr.mock_admin','no',false);
do $$ begin
  begin
    perform public.rr_gestao_empresa_teste_diagnostico('00000000-0000-4000-8000-000000000002');
    raise exception 'Cliente indevidamente autorizado';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('rr.mock_admin','yes',false);
select set_config('rr.mock_aal','aal1',false);
do $$ begin
  begin
    perform public.rr_gestao_empresa_teste_diagnostico('00000000-0000-4000-8000-000000000002');
    raise exception 'Admin sem MFA indevidamente autorizado';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('rr.mock_aal','aal2',false);
do $$ declare d jsonb; i uuid; begin
  d:=public.rr_gestao_empresa_teste_diagnostico('00000000-0000-4000-8000-000000000001');
  if d->>'total' is distinct from '0' or d->>'sem_vinculos' is distinct from 'true' then raise exception 'Resultado incorreto para empresa vazia'; end if;
  d:=public.rr_gestao_empresa_teste_diagnostico('00000000-0000-4000-8000-000000000002');
  if d->>'total' is distinct from '2' or d->>'sem_vinculos' is distinct from 'false' then raise exception 'Resultado incorreto para empresa vinculada'; end if;
  if not (d->'itens' @> '[{"origem":"public.rr_documentos","quantidade":1},{"origem":"storage.rr-documentos","quantidade":1}]'::jsonb) then raise exception 'Inventário incorreto'; end if;
  foreach i in array array['00000000-0000-4000-8000-000000000003'::uuid,'00000000-0000-4000-8000-000000000004'::uuid,'00000000-0000-4000-8000-000000000005'::uuid] loop
    begin
      perform public.rr_gestao_empresa_teste_diagnostico(i);
      raise exception 'Empresa inelegível autorizada';
    exception when invalid_parameter_value then null; end;
  end loop;
end $$;
reset role;
do $$ begin
  if has_function_privilege('anon','public.rr_gestao_empresa_teste_diagnostico(uuid)','EXECUTE') then raise exception 'Acesso anônimo'; end if;
  if (select count(*) from public.rr_empresas)<>5 or (select count(*) from public.rr_documentos)<>2 or (select count(*) from storage.objects)<>3 then raise exception 'Dados alterados pelo diagnóstico'; end if;
end $$;
select 'OK: diagnóstico, autorização e preservação dos dados fictícios' as resultado;
