-- Proposta de fila de envio Fase 6.1. Revisar e testar antes de aplicar.
-- Requer proposta de atividade previamente aplicada no ambiente isolado.
begin;
create table public.rr_push_eventos (
  id bigint generated always as identity primary key,
  empresa_id uuid not null references public.rr_empresas(id) on delete cascade,
  chave text not null,
  criado_em timestamptz not null default now(),
  unique(empresa_id,chave)
);
create table public.rr_push_entregas (
  evento_id bigint not null references public.rr_push_eventos(id) on delete cascade,
  endpoint text not null references public.rr_push_dispositivos(endpoint) on delete cascade,
  tentado_em timestamptz not null default now(),
  estado text not null default 'reservado' check(estado in ('reservado','enviado','falhou')),
  primary key(evento_id,endpoint)
);
alter table public.rr_push_eventos enable row level security;
alter table public.rr_push_entregas enable row level security;
revoke all on public.rr_push_eventos,public.rr_push_entregas from public,anon,authenticated;
grant select,insert,delete on public.rr_push_eventos to service_role;
grant usage,select on sequence public.rr_push_eventos_id_seq to service_role;
grant select,insert,update,delete on public.rr_push_entregas to service_role;
-- As funções de gatilho ficam em schema não exposto.
create schema if not exists rr_push_privado;
revoke all on schema rr_push_privado from public,anon,authenticated;
create function rr_push_privado.registrar_evento() returns trigger
language plpgsql security definer set search_path='' as $$
declare k text;
begin
 if tg_table_name='rr_documentos' then
   if new.status='publicado' then
     if tg_op='INSERT' then k:='documento:'||new.id;
     elsif old.status is distinct from new.status then k:='documento:'||new.id;
     end if;
   end if;
 elsif tg_table_name='rr_obrigacoes' then
   if new.status='Concluída' and new.data_pagamento is not null then
     if tg_op='INSERT' then k:='pagamento:'||new.id;
     elsif old.status is distinct from new.status or old.data_pagamento is distinct from new.data_pagamento then k:='pagamento:'||new.id;
     end if;
   end if;
 elsif tg_table_name='rr_comunicados' then k:='comunicado:'||new.id;
 end if;
 if k is not null and exists(select 1 from public.rr_empresas e where e.id=new.empresa_id and e.ativa) then
   insert into public.rr_push_eventos(empresa_id,chave,criado_em) values(new.empresa_id,k,clock_timestamp()) on conflict do nothing;
 end if;
 return new;
end;
$$;
revoke all on function rr_push_privado.registrar_evento() from public,anon,authenticated;
create trigger rr_push_doc_evento after insert or update of status on public.rr_documentos for each row execute function rr_push_privado.registrar_evento();
create trigger rr_push_pag_evento after insert or update of status,data_pagamento on public.rr_obrigacoes for each row execute function rr_push_privado.registrar_evento();
create trigger rr_push_com_evento after insert on public.rr_comunicados for each row execute function rr_push_privado.registrar_evento();
-- Exclusivo do servidor: gera avisos de vencimento e reserva lotes sem duplicidade.
create function public.rr_push_reservar_lote() returns table(evento_id bigint,endpoint text)
language plpgsql security invoker set search_path='' as $$
declare hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
 insert into public.rr_push_eventos(empresa_id,chave)
 select o.empresa_id,'vencimento:'||o.id||':'||o.vencimento
 from public.rr_obrigacoes o join public.rr_empresas em on em.id=o.empresa_id and em.ativa
 where o.status='Pendente' and o.data_pagamento is null and o.pagamento_informado is null
 and o.vencimento between hoje and hoje+5
 and exists (select 1 from public.rr_vinculos v join public.rr_push_dispositivos d on d.user_id=v.user_id where v.empresa_id=o.empresa_id)
 on conflict do nothing;
 insert into public.rr_push_eventos(empresa_id,chave)
 select o.empresa_id,'atraso:'||o.id||':'||o.vencimento
 from public.rr_obrigacoes o join public.rr_empresas em on em.id=o.empresa_id and em.ativa
 where o.status='Pendente' and o.data_pagamento is null and o.pagamento_informado is null
 and o.vencimento=hoje-1
 and exists (select 1 from public.rr_vinculos v join public.rr_push_dispositivos d on d.user_id=v.user_id where v.empresa_id=o.empresa_id)
 on conflict do nothing;
 return query
 with candidatos as (
  select e.id eid,d.endpoint ep
  from public.rr_push_eventos e
  join public.rr_empresas em on em.id=e.empresa_id and em.ativa
  join public.rr_vinculos v on v.empresa_id=e.empresa_id
  join public.rr_push_dispositivos d on d.user_id=v.user_id and d.criado_em<=e.criado_em
  where e.criado_em>now()-interval '24 hours'
    and e.criado_em>=coalesce(em.atividade_alterada_em,'-infinity'::timestamptz)
    and not exists(select 1 from public.rr_push_entregas t where t.evento_id=e.id and t.endpoint=d.endpoint)
  order by e.id,d.endpoint limit 30
 ), reservados as (
 insert into public.rr_push_entregas(evento_id,endpoint)
 select eid,ep from candidatos on conflict do nothing
 returning rr_push_entregas.evento_id,rr_push_entregas.endpoint
 ) select r.evento_id,r.endpoint from reservados r;
end;
$$;
revoke all on function public.rr_push_reservar_lote() from public,anon,authenticated;
grant execute on function public.rr_push_reservar_lote() to service_role;
-- Revalidação do vínculo imediatamente antes do envio.
create function public.rr_push_autorizado(p_evento bigint,p_endpoint text) returns boolean
language sql stable security invoker set search_path='' as $$
 select exists(select 1 from public.rr_push_eventos e join public.rr_empresas em on em.id=e.empresa_id and em.ativa
 join public.rr_vinculos v on v.empresa_id=e.empresa_id
 join public.rr_push_dispositivos d on d.user_id=v.user_id
 join public.rr_push_entregas t on t.evento_id=e.id and t.endpoint=d.endpoint
 where e.id=p_evento and e.criado_em>=coalesce(em.atividade_alterada_em,'-infinity'::timestamptz) and d.endpoint=p_endpoint and d.criado_em<=e.criado_em and t.estado='reservado')
$$;
revoke all on function public.rr_push_autorizado(bigint,text) from public,anon,authenticated;
grant execute on function public.rr_push_autorizado(bigint,text) to service_role;
commit;
