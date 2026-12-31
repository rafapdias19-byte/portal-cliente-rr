-- PROPOSTA: apenas ambiente isolado, não aplicar em produção sem testes.
begin;
alter table public.rr_empresas add column if not exists ambiente_teste boolean not null default false;
create schema if not exists rr_gestao_privada;
revoke all on schema rr_gestao_privada from public, anon, authenticated;
create table if not exists rr_gestao_privada.empresas_auditoria (
 id bigint generated always as identity primary key,
 empresa_id uuid not null, autor uuid not null, ocorrido_em timestamptz not null default now(),
 acao text not null check (acao in ('marcar_teste','desmarcar_teste','excluir_teste')),
 motivo text not null, antes jsonb not null
);
alter table rr_gestao_privada.empresas_auditoria enable row level security;
revoke all on table rr_gestao_privada.empresas_auditoria from public, anon, authenticated;
create or replace function public.rr_gestao_empresa_teste(
 p_id uuid, p_acao text, p_nome_confirmado text, p_motivo text
) returns void language plpgsql security definer set search_path=''
as $$
declare
 v public.rr_empresas%rowtype;
 v_motivo text := pg_catalog.btrim(p_motivo);
 v_dep record;
 v_existe boolean;
begin
 if auth.uid() is null or (auth.jwt()->>'aal') is distinct from 'aal2'
    or public.rr_admin() is distinct from true then
   raise exception 'Acesso negado' using errcode='42501';
 end if;
 if v_motivo is null or pg_catalog.length(v_motivo) not between 3 and 500 then
   raise exception 'Informe o motivo';
 end if;
 select * into v from public.rr_empresas where id=p_id for update;
 if not found or v.nome is distinct from p_nome_confirmado then
   raise exception 'Cadastro alterado ou indisponivel';
 end if;
 if p_acao='desmarcar_teste' then
   update public.rr_empresas set ambiente_teste=false where id=p_id;
 elsif p_acao in ('marcar_teste','excluir_teste') then
   if v.cnpj is not null then raise exception 'Empresas com CNPJ nao podem ser excluidas por este fluxo'; end if;
   if p_acao='marcar_teste' then
     update public.rr_empresas set ambiente_teste=true where id=p_id;
   else
   if v.ambiente_teste is not true then raise exception 'Marque explicitamente como teste antes de excluir'; end if;
   -- Verificar todas as FKs, inclusive as que fariam CASCADE.
   -- Falhar de forma segura para chaves compostas ou referências não previstas.
   for v_dep in
     select c.conrelid::pg_catalog.regclass as rel, a.attname as col,
       pg_catalog.cardinality(c.conkey) as n, b.attname as refcol
     from pg_catalog.pg_constraint c
     join pg_catalog.pg_attribute a on a.attrelid=c.conrelid and a.attnum=c.conkey[1]
     join pg_catalog.pg_attribute b on b.attrelid=c.confrelid and b.attnum=c.confkey[1]
     where c.contype='f' and c.confrelid='public.rr_empresas'::pg_catalog.regclass
   loop
     if v_dep.n<>1 or v_dep.refcol<>'id' then raise exception 'Dependencia exige revisao manual'; end if;
     execute pg_catalog.format('select exists(select 1 from %s where %I = $1)',v_dep.rel,v_dep.col)
       into v_existe using p_id;
     if v_existe then raise exception 'Empresa possui registros vinculados; exclusao bloqueada'; end if;
   end loop;
   lock table storage.objects in share mode nowait;
   if exists(select 1 from storage.objects where bucket_id='rr-documentos' and pg_catalog.split_part(name,'/',1)=p_id::text) then
     raise exception 'Empresa possui arquivos; exclusao bloqueada';
   end if;
     delete from public.rr_empresas where id=p_id and ambiente_teste and cnpj is null;
     if not found then raise exception 'Exclusao nao confirmada'; end if;
   end if;
 else raise exception 'Acao invalida';
 end if;
 insert into rr_gestao_privada.empresas_auditoria(empresa_id,autor,acao,motivo,antes)
 values(p_id,auth.uid(),p_acao,v_motivo,pg_catalog.to_jsonb(v));
end;
$$;
revoke all on function public.rr_gestao_empresa_teste(uuid,text,text,text) from public, anon, authenticated;
grant execute on function public.rr_gestao_empresa_teste(uuid,text,text,text) to authenticated;
commit;
-- Testes obrigatórios: AAL1 e cliente negados, empresa com CNPJ negada,
-- empresa sem marca negada para exclusão, dependências e arquivos bloqueiam
-- somente exclusão; marcação permitida com vínculos, auditoria e rollback atômicos.
-- Revisar referências sem FK, uploads em andamento e rotinas de convite/push
-- antes de liberar a exclusão. Nenhum registro real é removido nesta proposta.
