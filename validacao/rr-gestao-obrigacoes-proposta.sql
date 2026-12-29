-- PROPOSTA: aplicar somente em ambiente isolado antes da produção.
begin;
create schema if not exists rr_gestao_privada;
revoke all on schema rr_gestao_privada from public, anon, authenticated;
create table if not exists rr_gestao_privada.obrigacoes_auditoria (
 id bigint generated always as identity primary key,
 empresa_id uuid not null, obrigacao_id uuid not null,
 autor uuid not null, ocorrido_em timestamptz not null default now(),
 acao text not null check (acao in ('editar','baixar')),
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
 else
   raise exception 'Acao invalida';
 end if;
 insert into rr_gestao_privada.obrigacoes_auditoria
 (empresa_id,obrigacao_id,autor,acao,motivo,antes,depois)
 values(p_empresa,p_id,auth.uid(),p_acao,v_motivo,pg_catalog.to_jsonb(v_antes),pg_catalog.to_jsonb(v_depois));
end;
$$;
revoke all on function public.rr_gestao_obrigacao(uuid,uuid,text,text,date,numeric,text,date,numeric,date,text) from public, anon, authenticated;
grant execute on function public.rr_gestao_obrigacao(uuid,uuid,text,text,date,numeric,text,date,numeric,date,text) to authenticated;
commit;
-- Testar: anon, cliente AAL1/AAL2, administrador AAL1 negados; admin AAL2
-- permitido; empresa incorreta, estado alterado, pagamento informado,
-- data futura e motivo vazio negados; auditoria e rollback atômicos.
