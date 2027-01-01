-- PROPOSTA: testar em banco isolado. Não executar em produção automaticamente.
begin;
alter table public.rr_empresas add column if not exists ativa boolean not null default true;
alter table public.rr_empresas add column if not exists atividade_alterada_em timestamptz;
create schema if not exists rr_gestao_privada;
revoke all on schema rr_gestao_privada from public, anon, authenticated;
create table if not exists rr_gestao_privada.empresas_atividade_auditoria (
 id bigint generated always as identity primary key,
 empresa_id uuid not null, autor uuid not null, ocorrido_em timestamptz not null default now(),
 antes boolean not null, depois boolean not null, motivo text not null
);
alter table rr_gestao_privada.empresas_atividade_auditoria enable row level security;
revoke all on table rr_gestao_privada.empresas_atividade_auditoria from public, anon, authenticated;

-- Preserva acesso administrativo ao histórico e bloqueia cliente de empresa inativa.
create or replace function public.rr_acesso(empresa text)
returns boolean language sql stable security definer set search_path=''
as $rr$
 select exists(select 1 from public.rr_empresas e where e.id::text=empresa
 and (public.rr_admin() or (e.ativa and exists(select 1 from public.rr_vinculos v
 where v.empresa_id=e.id and v.user_id=(select auth.uid())))))
$rr$;
-- Políticas que consultam rr_vinculos diretamente também devem perder o vínculo
-- visível para clientes de empresas inativas. O vínculo físico é preservado.
drop policy if exists rr_vinculo_empresa_ativa on public.rr_vinculos;
create policy rr_vinculo_empresa_ativa on public.rr_vinculos
as restrictive for select to authenticated
using (public.rr_acesso(empresa_id::text));

create or replace function public.rr_gestao_empresa_atividade(
 p_id uuid, p_ativa_anterior boolean, p_ativa boolean, p_motivo text
) returns void language plpgsql security definer set search_path=''
as $rr$
declare v_antes boolean; v_motivo text:=pg_catalog.btrim(p_motivo);
begin
 if auth.uid() is null or (auth.jwt()->>'aal') is distinct from 'aal2'
 or public.rr_admin() is distinct from true then
  raise exception 'Acesso negado' using errcode='42501';
 end if;
 if p_ativa is null or p_ativa_anterior is null or p_ativa=p_ativa_anterior
 or v_motivo is null or pg_catalog.length(v_motivo) not between 3 and 500 then
  raise exception 'Dados invalidos';
 end if;
 select ativa into v_antes from public.rr_empresas where id=p_id for update;
 if not found or v_antes is distinct from p_ativa_anterior then
  raise exception 'Cadastro indisponivel ou alterado';
 end if;
 update public.rr_empresas set ativa=p_ativa, atividade_alterada_em=clock_timestamp() where id=p_id;
 insert into rr_gestao_privada.empresas_atividade_auditoria
 (empresa_id,autor,antes,depois,motivo) values(p_id,auth.uid(),v_antes,p_ativa,v_motivo);
end;
$rr$;
revoke all on function public.rr_gestao_empresa_atividade(uuid,boolean,boolean,text) from public, anon, authenticated;
grant execute on function public.rr_gestao_empresa_atividade(uuid,boolean,boolean,text) to authenticated;
commit;
-- Gate de liberação: revisar funções SECURITY DEFINER, serviços com service_role,
-- convites, push (inclusive fila existente), URLs assinadas já emitidas e storage.
-- Testar cliente com uma empresa inativa e outra ativa; admin AAL2; AAL1 e anônimo;
-- reativação, histórico, isolamento e manutenção de todas as fases.
-- Não considerar o bloqueio completo até aprovação dos testes de todos os canais.
