\set ON_ERROR_STOP on
-- Executar SOMENTE em uma instância PostgreSQL descartável, sem dados reais.
-- Exemplo: psql -X -d rr_gestao_teste_local -f validacao/teste-gestao-sql-local.sql
-- Requer PostgreSQL 15+, proprietário com capacidade de criar papéis.
do $$
begin
 if current_database() <> 'rr_gestao_teste_local'
 or to_regclass('public.rr_empresas') is not null
 or to_regnamespace('auth') is not null
 or to_regnamespace('storage') is not null then
  raise exception 'Use exclusivamente um banco novo e descartável rr_gestao_teste_local';
 end if;
end $$;
create role anon nologin;
create role authenticated nologin;
create schema auth;
create schema storage;
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create function auth.jwt() returns jsonb language sql stable as $$
 select jsonb_build_object('aal',nullif(current_setting('request.jwt.claim.aal',true),''))
$$;
grant usage on schema auth to authenticated,anon;
create table auth.users(id uuid primary key);
create table public.rr_empresas(id uuid primary key,nome text not null check(length(nome) between 1 and 200),cnpj text unique check(cnpj is null or cnpj ~ '^[0-9]{14}
create table public.rr_admins(user_id uuid primary key);
create table public.rr_vinculos(empresa_id uuid references public.rr_empresas(id) on delete cascade,user_id uuid references auth.users(id) on delete cascade,primary key(user_id,empresa_id));
create table storage.objects(bucket_id text,name text);
create table public.rr_obrigacoes(
 id uuid primary key,empresa_id uuid not null references public.rr_empresas(id),
 titulo text not null,categoria text,competencia date,vencimento date not null,
 valor numeric check(valor>=0),status text not null constraint rr_obrigacoes_status_check check(status in ('Pendente','Concluída')),
 pagamento_informado date,data_pagamento date,criado_por uuid,
 observacoes text, criado_em timestamptz not null default now(), informado_em timestamptz, informado_por uuid
);
create unique index rr_obrigacoes_chave_unica_v2 on public.rr_obrigacoes(empresa_id,lower(trim(titulo)),competencia,vencimento) nulls not distinct;
create unique index rr_obrigacoes_sem_duplicidade on public.rr_obrigacoes(empresa_id,lower(trim(titulo)),competencia,vencimento,valor);
create table public.rr_push_dispositivos(
 endpoint text primary key check(length(endpoint) between 20 and 2048 and endpoint like 'https://%'),
 user_id uuid not null references auth.users(id) on delete cascade,
 p256dh text not null check(p256dh ~ '^[A-Za-z0-9_-]{87}
create function public.rr_admin() returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(auth.jwt()->>'aal'='aal2',false) and exists(select 1 from public.rr_admins where user_id=auth.uid())
$$;
create function public.rr_acesso(empresa text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.rr_empresas e where e.id::text=empresa and (public.rr_admin() or exists(select 1 from public.rr_vinculos v where v.empresa_id=e.id and v.user_id=auth.uid())))
$$;
alter table public.rr_empresas enable row level security;
alter table public.rr_vinculos enable row level security;
alter table public.rr_obrigacoes enable row level security;
alter table public.rr_push_dispositivos enable row level security;
grant select on public.rr_empresas,public.rr_vinculos,public.rr_obrigacoes to authenticated;
grant select,insert,update,delete on public.rr_push_dispositivos to authenticated;
create policy empresa_read on public.rr_empresas for select to authenticated using(public.rr_acesso(id::text));
create policy vinculo_read on public.rr_vinculos for select to authenticated using(user_id=auth.uid() or public.rr_admin());
create policy obrigacao_read on public.rr_obrigacoes for select to authenticated using(public.rr_acesso(empresa_id::text));
create policy push_read on public.rr_push_dispositivos for select to authenticated using(user_id=auth.uid());
create policy push_delete on public.rr_push_dispositivos for delete to authenticated using(user_id=auth.uid());
create policy rr_push_insert on public.rr_push_dispositivos for insert to authenticated with check(user_id=auth.uid() and auth.jwt()->>'aal'='aal2');
create policy rr_push_update on public.rr_push_dispositivos for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid() and auth.jwt()->>'aal'='aal2');

\ir rr-gestao-empresas-teste-proposta.sql
\ir rr-gestao-empresas-atividade-proposta.sql
\ir rr-gestao-obrigacoes-proposta.sql
\ir rr-gestao-alertas-proposta.sql

-- Todos os dados abaixo são fictícios.
insert into auth.users values ('00000000-0000-0000-0000-000000000001'),('00000000-0000-0000-0000-000000000002'),('00000000-0000-0000-0000-000000000003'),('00000000-0000-0000-0000-000000000004');
insert into public.rr_admins values('00000000-0000-0000-0000-000000000001');
insert into public.rr_empresas(id,nome,cnpj) values
 ('10000000-0000-0000-0000-000000000001','Empresa A',null),
 ('10000000-0000-0000-0000-000000000002','Empresa B',null),
 ('10000000-0000-0000-0000-000000000003','Teste vazio',null),
 ('10000000-0000-0000-0000-000000000004','Cadastro protegido','00000000000000');
insert into public.rr_vinculos values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003');
insert into public.rr_obrigacoes(id,empresa_id,titulo,competencia,vencimento,valor,status)
 values('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','DAS',current_date-30,current_date-2,100,'Pendente');

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 if (select count(*) from public.rr_empresas) <> 1 then raise exception 'Isolamento inicial falhou'; end if;
 begin
  perform public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Teste de bloqueio');
  raise exception 'Cliente alterou empresa';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.rr_gestao_obrigacao('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','cancelar','DAS',current_date-2,100,null,null,null,null,'Teste de bloqueio');
  raise exception 'Cliente cancelou obrigação';
 exception when insufficient_privilege then null;
 end;
end $$;
insert into public.rr_push_dispositivos(endpoint,user_id,p256dh,auth) values('https://push.example.invalid/cliente-a','00000000-0000-0000-0000-000000000002',repeat('A',87),repeat('B',22));
insert into public.rr_push_dispositivos(endpoint,user_id,p256dh,auth) values('https://push.example.invalid/cliente-a','00000000-0000-0000-0000-000000000002',repeat('C',87),repeat('D',22)) on conflict(endpoint) do update set p256dh=excluded.p256dh,auth=excluded.auth;
do $$ begin
 begin
  insert into public.rr_push_dispositivos(endpoint,user_id,p256dh,auth) values('https://push.example.invalid/terceiro','00000000-0000-0000-0000-000000000003',repeat('A',87),repeat('B',22));
  raise exception 'Cliente registrou dispositivo de terceiro';
 exception when insufficient_privilege then null;
 end;
end $$;
do $ begin
 if not exists(select 1 from public.rr_push_dispositivos where p256dh=repeat('C',87)) then raise exception 'Atualização do próprio dispositivo falhou'; end if;
 begin
  update public.rr_push_dispositivos set user_id='00000000-0000-0000-0000-000000000003';
  raise exception 'Transferência indevida de dispositivo';
 exception when insufficient_privilege then null;
 end;
end $;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',false);
do $ begin
 if exists(select 1 from public.rr_push_dispositivos) then raise exception 'Dispositivo visível a outro cliente'; end if;
 begin
  insert into public.rr_push_dispositivos(endpoint,user_id,p256dh,auth) values('https://push.example.invalid/cliente-a',auth.uid(),repeat('A',87),repeat('B',22)) on conflict(endpoint) do update set user_id=excluded.user_id;
  raise exception 'Endpoint de terceiro apropriado';
 exception when insufficient_privilege then null;
 end;
end $;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',false);
do $ begin
 begin
  insert into public.rr_push_dispositivos(endpoint,user_id,p256dh,auth) values('https://push.example.invalid/sem-vinculo',auth.uid(),repeat('A',87),repeat('B',22));
  raise exception 'Usuário sem vínculo registrou dispositivo';
 exception when insufficient_privilege then null;
 end;
end $;
reset role;
set role anon;
do $ begin
 begin
  insert into public.rr_push_dispositivos(endpoint,user_id,p256dh,auth) values('https://push.example.invalid/anonimo','00000000-0000-0000-0000-000000000004',repeat('A',87),repeat('B',22));
  raise exception 'Anônimo registrou dispositivo';
 exception when insufficient_privilege then null;
 end;
end $;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 begin
  perform public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Teste MFA');
  raise exception 'Admin AAL1 alterou empresa';
 exception when insufficient_privilege then null;
 end;
end $$;
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Inativação fictícia');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 if exists(select 1 from public.rr_empresas) or exists(select 1 from public.rr_obrigacoes) or exists(select 1 from public.rr_vinculos) then
  raise exception 'Inativação não bloqueou consulta';
 end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',false,true,'Reativação fictícia');
select public.rr_gestao_obrigacao('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','substituir','DAS',current_date-2,100,null,current_date+10,120,null,'Guia fictícia substituída');
do $$ begin
 if (select count(*) from public.rr_obrigacoes where status='Substituída')<>1
 or (select sum(valor) from public.rr_obrigacoes where status='Pendente')<>120
 or exists(select 1 from public.rr_obrigacoes where data_pagamento is not null) then
  raise exception 'Substituição incorreta';
 end if;
end $$;
select public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000003','marcar_teste','Teste vazio','Cadastro fictício');
select public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000003','excluir_teste','Teste vazio','Exclusão fictícia');
do $$ begin
 if exists(select 1 from public.rr_empresas where id='10000000-0000-0000-0000-000000000003') then raise exception 'Exclusão não efetivada'; end if;
 begin
  perform public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000001','marcar_teste','Empresa A','Com vínculos');
  raise exception 'Empresa vinculada foi marcada indevidamente' using errcode='XX001';
 exception when raise_exception then null;
 end;
 begin
  perform public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000004','marcar_teste','Cadastro protegido','Com CNPJ');
  raise exception 'Empresa com CNPJ foi marcada indevidamente' using errcode='XX001';
 exception when raise_exception then null;
 end;
end $$;
reset role;
do $$ begin
 if (select count(*) from rr_gestao_privada.empresas_atividade_auditoria)<>2
 or (select count(*) from rr_gestao_privada.empresas_auditoria)<>2
 or (select count(*) from rr_gestao_privada.obrigacoes_auditoria)<>1 then raise exception 'Auditoria incompleta'; end if;
end $$;
\echo OK: cenários SQL sintéticos passaram
-- Esta fixture reduzida NÃO reproduz todo Supabase: Auth, Storage, push,
-- RPCs restantes, convites, fila, URLs assinadas e 12 fases exigem integração.
));
create table public.rr_admins(user_id uuid primary key);
create table public.rr_vinculos(empresa_id uuid references public.rr_empresas(id),user_id uuid,primary key(empresa_id,user_id));
create table storage.objects(bucket_id text,name text);
create table public.rr_obrigacoes(
 id uuid primary key,empresa_id uuid not null references public.rr_empresas(id),
 titulo text not null,categoria text,competencia date,vencimento date not null,
 valor numeric check(valor>=0),status text not null constraint rr_obrigacoes_status_check check(status in ('Pendente','Concluída')),
 pagamento_informado date,data_pagamento date,criado_por uuid
);
create unique index rr_obrigacoes_chave_unica_v2 on public.rr_obrigacoes(empresa_id,lower(trim(titulo)),competencia,vencimento) nulls not distinct;
create table public.rr_push_dispositivos(id uuid primary key,user_id uuid not null);
create function public.rr_admin() returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(auth.jwt()->>'aal'='aal2',false) and exists(select 1 from public.rr_admins where user_id=auth.uid())
$$;
create function public.rr_acesso(empresa text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.rr_empresas e where e.id::text=empresa and (public.rr_admin() or exists(select 1 from public.rr_vinculos v where v.empresa_id=e.id and v.user_id=auth.uid())))
$$;
alter table public.rr_empresas enable row level security;
alter table public.rr_vinculos enable row level security;
alter table public.rr_obrigacoes enable row level security;
alter table public.rr_push_dispositivos enable row level security;
grant select on public.rr_empresas,public.rr_vinculos,public.rr_obrigacoes to authenticated;
grant select,insert,update on public.rr_push_dispositivos to authenticated;
create policy empresa_read on public.rr_empresas for select to authenticated using(public.rr_acesso(id::text));
create policy vinculo_read on public.rr_vinculos for select to authenticated using(user_id=auth.uid() or public.rr_admin());
create policy obrigacao_read on public.rr_obrigacoes for select to authenticated using(public.rr_acesso(empresa_id::text));
create policy push_read on public.rr_push_dispositivos for select to authenticated using(user_id=auth.uid());
create policy rr_push_insert on public.rr_push_dispositivos for insert to authenticated with check(user_id=auth.uid() and auth.jwt()->>'aal'='aal2');
create policy rr_push_update on public.rr_push_dispositivos for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid() and auth.jwt()->>'aal'='aal2');

\ir rr-gestao-empresas-teste-proposta.sql
\ir rr-gestao-empresas-atividade-proposta.sql
\ir rr-gestao-obrigacoes-proposta.sql
\ir rr-gestao-alertas-proposta.sql

-- Todos os dados abaixo são fictícios.
insert into public.rr_admins values('00000000-0000-0000-0000-000000000001');
insert into public.rr_empresas(id,nome,cnpj) values
 ('10000000-0000-0000-0000-000000000001','Empresa A',null),
 ('10000000-0000-0000-0000-000000000002','Empresa B',null),
 ('10000000-0000-0000-0000-000000000003','Teste vazio',null),
 ('10000000-0000-0000-0000-000000000004','Cadastro protegido','00000000000000');
insert into public.rr_vinculos values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003');
insert into public.rr_obrigacoes(id,empresa_id,titulo,competencia,vencimento,valor,status)
 values('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','DAS',current_date-30,current_date-2,100,'Pendente');

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 if (select count(*) from public.rr_empresas) <> 1 then raise exception 'Isolamento inicial falhou'; end if;
 begin
  perform public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Teste de bloqueio');
  raise exception 'Cliente alterou empresa';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.rr_gestao_obrigacao('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','cancelar','DAS',current_date-2,100,null,null,null,null,'Teste de bloqueio');
  raise exception 'Cliente cancelou obrigação';
 exception when insufficient_privilege then null;
 end;
end $$;
insert into public.rr_push_dispositivos values('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002');
do $$ begin
 begin
  insert into public.rr_push_dispositivos values('30000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003');
  raise exception 'Cliente registrou dispositivo de terceiro';
 exception when insufficient_privilege then null;
 end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 begin
  perform public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Teste MFA');
  raise exception 'Admin AAL1 alterou empresa';
 exception when insufficient_privilege then null;
 end;
end $$;
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Inativação fictícia');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 if exists(select 1 from public.rr_empresas) or exists(select 1 from public.rr_obrigacoes) or exists(select 1 from public.rr_vinculos) then
  raise exception 'Inativação não bloqueou consulta';
 end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',false,true,'Reativação fictícia');
select public.rr_gestao_obrigacao('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','substituir','DAS',current_date-2,100,null,current_date+10,120,null,'Guia fictícia substituída');
do $$ begin
 if (select count(*) from public.rr_obrigacoes where status='Substituída')<>1
 or (select sum(valor) from public.rr_obrigacoes where status='Pendente')<>120
 or exists(select 1 from public.rr_obrigacoes where data_pagamento is not null) then
  raise exception 'Substituição incorreta';
 end if;
end $$;
select public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000003','marcar_teste','Teste vazio','Cadastro fictício');
select public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000003','excluir_teste','Teste vazio','Exclusão fictícia');
do $$ begin
 if exists(select 1 from public.rr_empresas where id='10000000-0000-0000-0000-000000000003') then raise exception 'Exclusão não efetivada'; end if;
 begin
  perform public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000001','marcar_teste','Empresa A','Com vínculos');
  raise exception 'Empresa vinculada foi marcada indevidamente' using errcode='XX001';
 exception when raise_exception then null;
 end;
 begin
  perform public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000004','marcar_teste','Cadastro protegido','Com CNPJ');
  raise exception 'Empresa com CNPJ foi marcada indevidamente' using errcode='XX001';
 exception when raise_exception then null;
 end;
end $$;
reset role;
do $$ begin
 if (select count(*) from rr_gestao_privada.empresas_atividade_auditoria)<>2
 or (select count(*) from rr_gestao_privada.empresas_auditoria)<>2
 or (select count(*) from rr_gestao_privada.obrigacoes_auditoria)<>1 then raise exception 'Auditoria incompleta'; end if;
end $$;
\echo OK: cenários SQL sintéticos passaram
-- Esta fixture reduzida NÃO reproduz todo Supabase: Auth, Storage, push,
-- RPCs restantes, convites, fila, URLs assinadas e 12 fases exigem integração.
),
 auth text not null check(auth ~ '^[A-Za-z0-9_-]{22}
create function public.rr_admin() returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(auth.jwt()->>'aal'='aal2',false) and exists(select 1 from public.rr_admins where user_id=auth.uid())
$$;
create function public.rr_acesso(empresa text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.rr_empresas e where e.id::text=empresa and (public.rr_admin() or exists(select 1 from public.rr_vinculos v where v.empresa_id=e.id and v.user_id=auth.uid())))
$$;
alter table public.rr_empresas enable row level security;
alter table public.rr_vinculos enable row level security;
alter table public.rr_obrigacoes enable row level security;
alter table public.rr_push_dispositivos enable row level security;
grant select on public.rr_empresas,public.rr_vinculos,public.rr_obrigacoes to authenticated;
grant select,insert,update on public.rr_push_dispositivos to authenticated;
create policy empresa_read on public.rr_empresas for select to authenticated using(public.rr_acesso(id::text));
create policy vinculo_read on public.rr_vinculos for select to authenticated using(user_id=auth.uid() or public.rr_admin());
create policy obrigacao_read on public.rr_obrigacoes for select to authenticated using(public.rr_acesso(empresa_id::text));
create policy push_read on public.rr_push_dispositivos for select to authenticated using(user_id=auth.uid());
create policy rr_push_insert on public.rr_push_dispositivos for insert to authenticated with check(user_id=auth.uid() and auth.jwt()->>'aal'='aal2');
create policy rr_push_update on public.rr_push_dispositivos for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid() and auth.jwt()->>'aal'='aal2');

\ir rr-gestao-empresas-teste-proposta.sql
\ir rr-gestao-empresas-atividade-proposta.sql
\ir rr-gestao-obrigacoes-proposta.sql
\ir rr-gestao-alertas-proposta.sql

-- Todos os dados abaixo são fictícios.
insert into public.rr_admins values('00000000-0000-0000-0000-000000000001');
insert into public.rr_empresas(id,nome,cnpj) values
 ('10000000-0000-0000-0000-000000000001','Empresa A',null),
 ('10000000-0000-0000-0000-000000000002','Empresa B',null),
 ('10000000-0000-0000-0000-000000000003','Teste vazio',null),
 ('10000000-0000-0000-0000-000000000004','Cadastro protegido','00000000000000');
insert into public.rr_vinculos values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003');
insert into public.rr_obrigacoes(id,empresa_id,titulo,competencia,vencimento,valor,status)
 values('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','DAS',current_date-30,current_date-2,100,'Pendente');

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 if (select count(*) from public.rr_empresas) <> 1 then raise exception 'Isolamento inicial falhou'; end if;
 begin
  perform public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Teste de bloqueio');
  raise exception 'Cliente alterou empresa';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.rr_gestao_obrigacao('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','cancelar','DAS',current_date-2,100,null,null,null,null,'Teste de bloqueio');
  raise exception 'Cliente cancelou obrigação';
 exception when insufficient_privilege then null;
 end;
end $$;
insert into public.rr_push_dispositivos values('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002');
do $$ begin
 begin
  insert into public.rr_push_dispositivos values('30000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003');
  raise exception 'Cliente registrou dispositivo de terceiro';
 exception when insufficient_privilege then null;
 end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 begin
  perform public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Teste MFA');
  raise exception 'Admin AAL1 alterou empresa';
 exception when insufficient_privilege then null;
 end;
end $$;
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Inativação fictícia');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 if exists(select 1 from public.rr_empresas) or exists(select 1 from public.rr_obrigacoes) or exists(select 1 from public.rr_vinculos) then
  raise exception 'Inativação não bloqueou consulta';
 end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',false,true,'Reativação fictícia');
select public.rr_gestao_obrigacao('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','substituir','DAS',current_date-2,100,null,current_date+10,120,null,'Guia fictícia substituída');
do $$ begin
 if (select count(*) from public.rr_obrigacoes where status='Substituída')<>1
 or (select sum(valor) from public.rr_obrigacoes where status='Pendente')<>120
 or exists(select 1 from public.rr_obrigacoes where data_pagamento is not null) then
  raise exception 'Substituição incorreta';
 end if;
end $$;
select public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000003','marcar_teste','Teste vazio','Cadastro fictício');
select public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000003','excluir_teste','Teste vazio','Exclusão fictícia');
do $$ begin
 if exists(select 1 from public.rr_empresas where id='10000000-0000-0000-0000-000000000003') then raise exception 'Exclusão não efetivada'; end if;
 begin
  perform public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000001','marcar_teste','Empresa A','Com vínculos');
  raise exception 'Empresa vinculada foi marcada indevidamente' using errcode='XX001';
 exception when raise_exception then null;
 end;
 begin
  perform public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000004','marcar_teste','Cadastro protegido','Com CNPJ');
  raise exception 'Empresa com CNPJ foi marcada indevidamente' using errcode='XX001';
 exception when raise_exception then null;
 end;
end $$;
reset role;
do $$ begin
 if (select count(*) from rr_gestao_privada.empresas_atividade_auditoria)<>2
 or (select count(*) from rr_gestao_privada.empresas_auditoria)<>2
 or (select count(*) from rr_gestao_privada.obrigacoes_auditoria)<>1 then raise exception 'Auditoria incompleta'; end if;
end $$;
\echo OK: cenários SQL sintéticos passaram
-- Esta fixture reduzida NÃO reproduz todo Supabase: Auth, Storage, push,
-- RPCs restantes, convites, fila, URLs assinadas e 12 fases exigem integração.
));
create table public.rr_admins(user_id uuid primary key);
create table public.rr_vinculos(empresa_id uuid references public.rr_empresas(id),user_id uuid,primary key(empresa_id,user_id));
create table storage.objects(bucket_id text,name text);
create table public.rr_obrigacoes(
 id uuid primary key,empresa_id uuid not null references public.rr_empresas(id),
 titulo text not null,categoria text,competencia date,vencimento date not null,
 valor numeric check(valor>=0),status text not null constraint rr_obrigacoes_status_check check(status in ('Pendente','Concluída')),
 pagamento_informado date,data_pagamento date,criado_por uuid
);
create unique index rr_obrigacoes_chave_unica_v2 on public.rr_obrigacoes(empresa_id,lower(trim(titulo)),competencia,vencimento) nulls not distinct;
create table public.rr_push_dispositivos(id uuid primary key,user_id uuid not null);
create function public.rr_admin() returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(auth.jwt()->>'aal'='aal2',false) and exists(select 1 from public.rr_admins where user_id=auth.uid())
$$;
create function public.rr_acesso(empresa text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.rr_empresas e where e.id::text=empresa and (public.rr_admin() or exists(select 1 from public.rr_vinculos v where v.empresa_id=e.id and v.user_id=auth.uid())))
$$;
alter table public.rr_empresas enable row level security;
alter table public.rr_vinculos enable row level security;
alter table public.rr_obrigacoes enable row level security;
alter table public.rr_push_dispositivos enable row level security;
grant select on public.rr_empresas,public.rr_vinculos,public.rr_obrigacoes to authenticated;
grant select,insert,update on public.rr_push_dispositivos to authenticated;
create policy empresa_read on public.rr_empresas for select to authenticated using(public.rr_acesso(id::text));
create policy vinculo_read on public.rr_vinculos for select to authenticated using(user_id=auth.uid() or public.rr_admin());
create policy obrigacao_read on public.rr_obrigacoes for select to authenticated using(public.rr_acesso(empresa_id::text));
create policy push_read on public.rr_push_dispositivos for select to authenticated using(user_id=auth.uid());
create policy rr_push_insert on public.rr_push_dispositivos for insert to authenticated with check(user_id=auth.uid() and auth.jwt()->>'aal'='aal2');
create policy rr_push_update on public.rr_push_dispositivos for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid() and auth.jwt()->>'aal'='aal2');

\ir rr-gestao-empresas-teste-proposta.sql
\ir rr-gestao-empresas-atividade-proposta.sql
\ir rr-gestao-obrigacoes-proposta.sql
\ir rr-gestao-alertas-proposta.sql

-- Todos os dados abaixo são fictícios.
insert into public.rr_admins values('00000000-0000-0000-0000-000000000001');
insert into public.rr_empresas(id,nome,cnpj) values
 ('10000000-0000-0000-0000-000000000001','Empresa A',null),
 ('10000000-0000-0000-0000-000000000002','Empresa B',null),
 ('10000000-0000-0000-0000-000000000003','Teste vazio',null),
 ('10000000-0000-0000-0000-000000000004','Cadastro protegido','00000000000000');
insert into public.rr_vinculos values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003');
insert into public.rr_obrigacoes(id,empresa_id,titulo,competencia,vencimento,valor,status)
 values('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','DAS',current_date-30,current_date-2,100,'Pendente');

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 if (select count(*) from public.rr_empresas) <> 1 then raise exception 'Isolamento inicial falhou'; end if;
 begin
  perform public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Teste de bloqueio');
  raise exception 'Cliente alterou empresa';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.rr_gestao_obrigacao('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','cancelar','DAS',current_date-2,100,null,null,null,null,'Teste de bloqueio');
  raise exception 'Cliente cancelou obrigação';
 exception when insufficient_privilege then null;
 end;
end $$;
insert into public.rr_push_dispositivos values('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002');
do $$ begin
 begin
  insert into public.rr_push_dispositivos values('30000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003');
  raise exception 'Cliente registrou dispositivo de terceiro';
 exception when insufficient_privilege then null;
 end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 begin
  perform public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Teste MFA');
  raise exception 'Admin AAL1 alterou empresa';
 exception when insufficient_privilege then null;
 end;
end $$;
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Inativação fictícia');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 if exists(select 1 from public.rr_empresas) or exists(select 1 from public.rr_obrigacoes) or exists(select 1 from public.rr_vinculos) then
  raise exception 'Inativação não bloqueou consulta';
 end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',false,true,'Reativação fictícia');
select public.rr_gestao_obrigacao('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','substituir','DAS',current_date-2,100,null,current_date+10,120,null,'Guia fictícia substituída');
do $$ begin
 if (select count(*) from public.rr_obrigacoes where status='Substituída')<>1
 or (select sum(valor) from public.rr_obrigacoes where status='Pendente')<>120
 or exists(select 1 from public.rr_obrigacoes where data_pagamento is not null) then
  raise exception 'Substituição incorreta';
 end if;
end $$;
select public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000003','marcar_teste','Teste vazio','Cadastro fictício');
select public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000003','excluir_teste','Teste vazio','Exclusão fictícia');
do $$ begin
 if exists(select 1 from public.rr_empresas where id='10000000-0000-0000-0000-000000000003') then raise exception 'Exclusão não efetivada'; end if;
 begin
  perform public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000001','marcar_teste','Empresa A','Com vínculos');
  raise exception 'Empresa vinculada foi marcada indevidamente' using errcode='XX001';
 exception when raise_exception then null;
 end;
 begin
  perform public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000004','marcar_teste','Cadastro protegido','Com CNPJ');
  raise exception 'Empresa com CNPJ foi marcada indevidamente' using errcode='XX001';
 exception when raise_exception then null;
 end;
end $$;
reset role;
do $$ begin
 if (select count(*) from rr_gestao_privada.empresas_atividade_auditoria)<>2
 or (select count(*) from rr_gestao_privada.empresas_auditoria)<>2
 or (select count(*) from rr_gestao_privada.obrigacoes_auditoria)<>1 then raise exception 'Auditoria incompleta'; end if;
end $$;
\echo OK: cenários SQL sintéticos passaram
-- Esta fixture reduzida NÃO reproduz todo Supabase: Auth, Storage, push,
-- RPCs restantes, convites, fila, URLs assinadas e 12 fases exigem integração.
),
 criado_em timestamptz not null default now(), atualizado_em timestamptz not null default now()
);
create function public.rr_admin() returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(auth.jwt()->>'aal'='aal2',false) and exists(select 1 from public.rr_admins where user_id=auth.uid())
$$;
create function public.rr_acesso(empresa text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.rr_empresas e where e.id::text=empresa and (public.rr_admin() or exists(select 1 from public.rr_vinculos v where v.empresa_id=e.id and v.user_id=auth.uid())))
$$;
alter table public.rr_empresas enable row level security;
alter table public.rr_vinculos enable row level security;
alter table public.rr_obrigacoes enable row level security;
alter table public.rr_push_dispositivos enable row level security;
grant select on public.rr_empresas,public.rr_vinculos,public.rr_obrigacoes to authenticated;
grant select,insert,update on public.rr_push_dispositivos to authenticated;
create policy empresa_read on public.rr_empresas for select to authenticated using(public.rr_acesso(id::text));
create policy vinculo_read on public.rr_vinculos for select to authenticated using(user_id=auth.uid() or public.rr_admin());
create policy obrigacao_read on public.rr_obrigacoes for select to authenticated using(public.rr_acesso(empresa_id::text));
create policy push_read on public.rr_push_dispositivos for select to authenticated using(user_id=auth.uid());
create policy rr_push_insert on public.rr_push_dispositivos for insert to authenticated with check(user_id=auth.uid() and auth.jwt()->>'aal'='aal2');
create policy rr_push_update on public.rr_push_dispositivos for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid() and auth.jwt()->>'aal'='aal2');

\ir rr-gestao-empresas-teste-proposta.sql
\ir rr-gestao-empresas-atividade-proposta.sql
\ir rr-gestao-obrigacoes-proposta.sql
\ir rr-gestao-alertas-proposta.sql

-- Todos os dados abaixo são fictícios.
insert into public.rr_admins values('00000000-0000-0000-0000-000000000001');
insert into public.rr_empresas(id,nome,cnpj) values
 ('10000000-0000-0000-0000-000000000001','Empresa A',null),
 ('10000000-0000-0000-0000-000000000002','Empresa B',null),
 ('10000000-0000-0000-0000-000000000003','Teste vazio',null),
 ('10000000-0000-0000-0000-000000000004','Cadastro protegido','00000000000000');
insert into public.rr_vinculos values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003');
insert into public.rr_obrigacoes(id,empresa_id,titulo,competencia,vencimento,valor,status)
 values('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','DAS',current_date-30,current_date-2,100,'Pendente');

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 if (select count(*) from public.rr_empresas) <> 1 then raise exception 'Isolamento inicial falhou'; end if;
 begin
  perform public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Teste de bloqueio');
  raise exception 'Cliente alterou empresa';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.rr_gestao_obrigacao('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','cancelar','DAS',current_date-2,100,null,null,null,null,'Teste de bloqueio');
  raise exception 'Cliente cancelou obrigação';
 exception when insufficient_privilege then null;
 end;
end $$;
insert into public.rr_push_dispositivos values('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002');
do $$ begin
 begin
  insert into public.rr_push_dispositivos values('30000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003');
  raise exception 'Cliente registrou dispositivo de terceiro';
 exception when insufficient_privilege then null;
 end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 begin
  perform public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Teste MFA');
  raise exception 'Admin AAL1 alterou empresa';
 exception when insufficient_privilege then null;
 end;
end $$;
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Inativação fictícia');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 if exists(select 1 from public.rr_empresas) or exists(select 1 from public.rr_obrigacoes) or exists(select 1 from public.rr_vinculos) then
  raise exception 'Inativação não bloqueou consulta';
 end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',false,true,'Reativação fictícia');
select public.rr_gestao_obrigacao('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','substituir','DAS',current_date-2,100,null,current_date+10,120,null,'Guia fictícia substituída');
do $$ begin
 if (select count(*) from public.rr_obrigacoes where status='Substituída')<>1
 or (select sum(valor) from public.rr_obrigacoes where status='Pendente')<>120
 or exists(select 1 from public.rr_obrigacoes where data_pagamento is not null) then
  raise exception 'Substituição incorreta';
 end if;
end $$;
select public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000003','marcar_teste','Teste vazio','Cadastro fictício');
select public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000003','excluir_teste','Teste vazio','Exclusão fictícia');
do $$ begin
 if exists(select 1 from public.rr_empresas where id='10000000-0000-0000-0000-000000000003') then raise exception 'Exclusão não efetivada'; end if;
 begin
  perform public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000001','marcar_teste','Empresa A','Com vínculos');
  raise exception 'Empresa vinculada foi marcada indevidamente' using errcode='XX001';
 exception when raise_exception then null;
 end;
 begin
  perform public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000004','marcar_teste','Cadastro protegido','Com CNPJ');
  raise exception 'Empresa com CNPJ foi marcada indevidamente' using errcode='XX001';
 exception when raise_exception then null;
 end;
end $$;
reset role;
do $$ begin
 if (select count(*) from rr_gestao_privada.empresas_atividade_auditoria)<>2
 or (select count(*) from rr_gestao_privada.empresas_auditoria)<>2
 or (select count(*) from rr_gestao_privada.obrigacoes_auditoria)<>1 then raise exception 'Auditoria incompleta'; end if;
end $$;
\echo OK: cenários SQL sintéticos passaram
-- Esta fixture reduzida NÃO reproduz todo Supabase: Auth, Storage, push,
-- RPCs restantes, convites, fila, URLs assinadas e 12 fases exigem integração.
));
create table public.rr_admins(user_id uuid primary key);
create table public.rr_vinculos(empresa_id uuid references public.rr_empresas(id),user_id uuid,primary key(empresa_id,user_id));
create table storage.objects(bucket_id text,name text);
create table public.rr_obrigacoes(
 id uuid primary key,empresa_id uuid not null references public.rr_empresas(id),
 titulo text not null,categoria text,competencia date,vencimento date not null,
 valor numeric check(valor>=0),status text not null constraint rr_obrigacoes_status_check check(status in ('Pendente','Concluída')),
 pagamento_informado date,data_pagamento date,criado_por uuid
);
create unique index rr_obrigacoes_chave_unica_v2 on public.rr_obrigacoes(empresa_id,lower(trim(titulo)),competencia,vencimento) nulls not distinct;
create table public.rr_push_dispositivos(id uuid primary key,user_id uuid not null);
create function public.rr_admin() returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(auth.jwt()->>'aal'='aal2',false) and exists(select 1 from public.rr_admins where user_id=auth.uid())
$$;
create function public.rr_acesso(empresa text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.rr_empresas e where e.id::text=empresa and (public.rr_admin() or exists(select 1 from public.rr_vinculos v where v.empresa_id=e.id and v.user_id=auth.uid())))
$$;
alter table public.rr_empresas enable row level security;
alter table public.rr_vinculos enable row level security;
alter table public.rr_obrigacoes enable row level security;
alter table public.rr_push_dispositivos enable row level security;
grant select on public.rr_empresas,public.rr_vinculos,public.rr_obrigacoes to authenticated;
grant select,insert,update on public.rr_push_dispositivos to authenticated;
create policy empresa_read on public.rr_empresas for select to authenticated using(public.rr_acesso(id::text));
create policy vinculo_read on public.rr_vinculos for select to authenticated using(user_id=auth.uid() or public.rr_admin());
create policy obrigacao_read on public.rr_obrigacoes for select to authenticated using(public.rr_acesso(empresa_id::text));
create policy push_read on public.rr_push_dispositivos for select to authenticated using(user_id=auth.uid());
create policy rr_push_insert on public.rr_push_dispositivos for insert to authenticated with check(user_id=auth.uid() and auth.jwt()->>'aal'='aal2');
create policy rr_push_update on public.rr_push_dispositivos for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid() and auth.jwt()->>'aal'='aal2');

\ir rr-gestao-empresas-teste-proposta.sql
\ir rr-gestao-empresas-atividade-proposta.sql
\ir rr-gestao-obrigacoes-proposta.sql
\ir rr-gestao-alertas-proposta.sql

-- Todos os dados abaixo são fictícios.
insert into public.rr_admins values('00000000-0000-0000-0000-000000000001');
insert into public.rr_empresas(id,nome,cnpj) values
 ('10000000-0000-0000-0000-000000000001','Empresa A',null),
 ('10000000-0000-0000-0000-000000000002','Empresa B',null),
 ('10000000-0000-0000-0000-000000000003','Teste vazio',null),
 ('10000000-0000-0000-0000-000000000004','Cadastro protegido','00000000000000');
insert into public.rr_vinculos values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003');
insert into public.rr_obrigacoes(id,empresa_id,titulo,competencia,vencimento,valor,status)
 values('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','DAS',current_date-30,current_date-2,100,'Pendente');

set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 if (select count(*) from public.rr_empresas) <> 1 then raise exception 'Isolamento inicial falhou'; end if;
 begin
  perform public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Teste de bloqueio');
  raise exception 'Cliente alterou empresa';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.rr_gestao_obrigacao('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','cancelar','DAS',current_date-2,100,null,null,null,null,'Teste de bloqueio');
  raise exception 'Cliente cancelou obrigação';
 exception when insufficient_privilege then null;
 end;
end $$;
insert into public.rr_push_dispositivos values('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002');
do $$ begin
 begin
  insert into public.rr_push_dispositivos values('30000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003');
  raise exception 'Cliente registrou dispositivo de terceiro';
 exception when insufficient_privilege then null;
 end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 begin
  perform public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Teste MFA');
  raise exception 'Admin AAL1 alterou empresa';
 exception when insufficient_privilege then null;
 end;
end $$;
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',true,false,'Inativação fictícia');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
select set_config('request.jwt.claim.aal','aal1',false);
do $$ begin
 if exists(select 1 from public.rr_empresas) or exists(select 1 from public.rr_obrigacoes) or exists(select 1 from public.rr_vinculos) then
  raise exception 'Inativação não bloqueou consulta';
 end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
select set_config('request.jwt.claim.aal','aal2',false);
select public.rr_gestao_empresa_atividade('10000000-0000-0000-0000-000000000001',false,true,'Reativação fictícia');
select public.rr_gestao_obrigacao('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','substituir','DAS',current_date-2,100,null,current_date+10,120,null,'Guia fictícia substituída');
do $$ begin
 if (select count(*) from public.rr_obrigacoes where status='Substituída')<>1
 or (select sum(valor) from public.rr_obrigacoes where status='Pendente')<>120
 or exists(select 1 from public.rr_obrigacoes where data_pagamento is not null) then
  raise exception 'Substituição incorreta';
 end if;
end $$;
select public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000003','marcar_teste','Teste vazio','Cadastro fictício');
select public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000003','excluir_teste','Teste vazio','Exclusão fictícia');
do $$ begin
 if exists(select 1 from public.rr_empresas where id='10000000-0000-0000-0000-000000000003') then raise exception 'Exclusão não efetivada'; end if;
 begin
  perform public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000001','marcar_teste','Empresa A','Com vínculos');
  raise exception 'Empresa vinculada foi marcada indevidamente' using errcode='XX001';
 exception when raise_exception then null;
 end;
 begin
  perform public.rr_gestao_empresa_teste('10000000-0000-0000-0000-000000000004','marcar_teste','Cadastro protegido','Com CNPJ');
  raise exception 'Empresa com CNPJ foi marcada indevidamente' using errcode='XX001';
 exception when raise_exception then null;
 end;
end $$;
reset role;
do $$ begin
 if (select count(*) from rr_gestao_privada.empresas_atividade_auditoria)<>2
 or (select count(*) from rr_gestao_privada.empresas_auditoria)<>2
 or (select count(*) from rr_gestao_privada.obrigacoes_auditoria)<>1 then raise exception 'Auditoria incompleta'; end if;
end $$;
\echo OK: cenários SQL sintéticos passaram
-- Esta fixture reduzida NÃO reproduz todo Supabase: Auth, Storage, push,
-- RPCs restantes, convites, fila, URLs assinadas e 12 fases exigem integração.
