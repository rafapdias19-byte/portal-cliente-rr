-- PROPOSTA: aplicar somente em ambiente isolado antes da produção.
begin;
alter table public.rr_obrigacoes drop constraint rr_obrigacoes_status_check;
alter table public.rr_obrigacoes add constraint rr_obrigacoes_status_check
 check (status in ('Pendente','Concluída','Cancelada','Substituída'));
alter table public.rr_obrigacoes add column if not exists substitui_id uuid references public.rr_obrigacoes(id);
create unique index if not exists rr_obrigacoes_substitui_unico on public.rr_obrigacoes(substitui_id) where substitui_id is not null;
create schema if not exists rr_gestao_privada;
revoke all on schema rr_gestao_privada from public, anon, authenticated;
create table if not exists rr_gestao_privada.obrigacoes_auditoria (
 id bigint generated always as identity primary key,
 empresa_id uuid not null, obrigacao_id uuid not null,
 autor uuid not null, ocorrido_em timestamptz not null default now(),
 acao text not null check (acao in ('editar','baixar','cancelar','substituir')),
 motivo text not null, antes jsonb not null, depois jsonb not null
);
alter table rr_gestao_privada.obrigacoes_auditoria enable row level security;
revoke all on table rr_gestao_privada.obrigacoes_auditoria from public, anon, authenticated;

-- A tabela original não concede UPDATE a authenticated. A RPC é estreita,
-- valida AAL2/administrador, limita por empresa e não altera vínculos.
create or replace function public.rr_gestao_obrigacao(
 p_empresa uuid, p_id uuid, p_acao text,
 p_titulo_anterior text, p_vencimento_anterior date, p_valor_anterior numeric,
 p_titulo text, p_vencimento date, p_valor numeric, p_pagamento date, p_motivo text
) returns void
language plpgsql security definer set search_path = ''
as $$
declare
 v_antes public.rr_obrigacoes%rowtype;
 v_depois public.rr_obrigacoes%rowtype;
 v_nova public.rr_obrigacoes%rowtype;
 v_motivo text := pg_catalog.btrim(p_motivo);
begin
 if auth.uid() is null or (auth.jwt()->>'aal') is distinct from 'aal2'
    or public.rr_admin() is distinct from true
    or public.rr_acesso(p_empresa::text) is distinct from true then
   raise exception 'Acesso negado' using errcode='42501';
 end if;
 if v_motivo is null or pg_catalog.length(v_motivo) not between 3 and 500 then
   raise exception 'Informe o motivo (3 a 500 caracteres)';
 end if;
 select * into v_antes from public.rr_obrigacoes
 where id=p_id and empresa_id=p_empresa for update;
 if not found or v_antes.status is distinct from 'Pendente'
    or v_antes.data_pagamento is not null or v_antes.pagamento_informado is not null
    or v_antes.titulo is distinct from p_titulo_anterior
    or v_antes.vencimento is distinct from p_vencimento_anterior
    or v_antes.valor is distinct from p_valor_anterior then
   raise exception 'Registro indisponivel ou alterado; atualize a consulta';
 end if;
 if p_acao='editar' then
   if p_titulo is null or pg_catalog.length(pg_catalog.btrim(p_titulo)) not between 1 and 200
      or p_vencimento is null or (p_valor is not null and (p_valor<0 or p_valor::text in ('NaN','Infinity','-Infinity'))) then
      raise exception 'Dados invalidos';
   end if;
   update public.rr_obrigacoes set titulo=pg_catalog.btrim(p_titulo),
      vencimento=p_vencimento, valor=p_valor
   where id=p_id and empresa_id=p_empresa returning * into v_depois;
 elsif p_acao='baixar' then
   if p_pagamento is null or p_pagamento > pg_catalog.timezone('America/Sao_Paulo',pg_catalog.now())::date then
     raise exception 'Data de pagamento invalida';
   end if;
   update public.rr_obrigacoes set data_pagamento=p_pagamento,status='Concluída'
   where id=p_id and empresa_id=p_empresa returning * into v_depois;
 elsif p_acao='cancelar' then
   update public.rr_obrigacoes set status='Cancelada'
   where id=p_id and empresa_id=p_empresa returning * into v_depois;
 elsif p_acao='substituir' then
   if p_vencimento is null or p_vencimento<=v_antes.vencimento
      or p_vencimento<pg_catalog.timezone('America/Sao_Paulo',pg_catalog.now())::date
      or (p_valor is not null and (p_valor<0 or p_valor::text in ('NaN','Infinity','-Infinity'))) then
     raise exception 'Novo vencimento ou valor invalido';
   end if;
   update public.rr_obrigacoes set status='Substituída'
   where id=p_id and empresa_id=p_empresa returning * into v_depois;
   insert into public.rr_obrigacoes (id,empresa_id,titulo,categoria,competencia,vencimento,valor,status,criado_por,substitui_id)
   values(pg_catalog.gen_random_uuid(),p_empresa,v_antes.titulo,v_antes.categoria,v_antes.competencia,p_vencimento,p_valor,'Pendente',auth.uid(),p_id)
   returning * into v_nova;
 else
   raise exception 'Acao invalida';
 end if;
 insert into rr_gestao_privada.obrigacoes_auditoria
 (empresa_id,obrigacao_id,autor,acao,motivo,antes,depois)
 values(p_empresa,p_id,auth.uid(),p_acao,v_motivo,pg_catalog.to_jsonb(v_antes),pg_catalog.to_jsonb(v_depois)||case when p_acao='substituir' then pg_catalog.jsonb_build_object('nova_obrigacao',pg_catalog.to_jsonb(v_nova)) else '{}'::jsonb end);
end;
$$;
revoke all on function public.rr_gestao_obrigacao(uuid,uuid,text,text,date,numeric,text,date,numeric,date,text) from public, anon, authenticated;
grant execute on function public.rr_gestao_obrigacao(uuid,uuid,text,text,date,numeric,text,date,numeric,date,text) to authenticated;
-- Preserva assinatura e permissões da consulta existente.
create or replace function public.rr_f5_listar_obrigacoes(p_empresa_id uuid)
returns table(id uuid, empresa_id uuid, titulo text, categoria text, competencia date, vencimento date, valor numeric, status text, pagamento_informado date, data_pagamento date, situacao text)
language sql stable set search_path=''
as $$
select o.id,o.empresa_id,o.titulo,o.categoria,o.competencia,o.vencimento,o.valor,o.status,o.pagamento_informado,o.data_pagamento,
 case when o.status in ('Concluída','Cancelada','Substituída') then o.status
 when o.pagamento_informado is not null then 'Aguardando conferência'
 when o.vencimento is null then 'Sem vencimento'
 when o.vencimento < pg_catalog.timezone('America/Sao_Paulo',pg_catalog.now())::date then 'Vencida'
 when o.vencimento = pg_catalog.timezone('America/Sao_Paulo',pg_catalog.now())::date then 'Vence hoje'
 else 'A vencer' end
from public.rr_obrigacoes o where o.empresa_id=p_empresa_id
 and auth.uid() is not null and public.rr_acesso(o.empresa_id::text) is true
order by o.vencimento nulls last,o.id;
$$;
commit;
-- Substituição de registro no portal, não emissão ou cancelamento fiscal.
-- Validar duplicidade e rollback, notificações pendentes já enfileiradas,
-- totais e histórico, além de todas as permissões existentes.
-- Testar: anon, cliente AAL1/AAL2, administrador AAL1 negados; admin AAL2
-- permitido; empresa incorreta, estado alterado, pagamento informado,
-- data futura e motivo vazio negados; auditoria e rollback atômicos.
