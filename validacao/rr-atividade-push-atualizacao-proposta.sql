-- Proposta para instalações que JÁ possuem a fila; aplicar somente após atividade, em laboratório.
begin;
create or replace function rr_push_privado.registrar_evento() returns trigger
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
create or replace function public.rr_push_reservar_lote() returns table(evento_id bigint,endpoint text)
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
create or replace function public.rr_push_autorizado(p_evento bigint,p_endpoint text) returns boolean
language sql stable security invoker set search_path='' as $$
 select exists(select 1 from public.rr_push_eventos e join public.rr_empresas em on em.id=e.empresa_id and em.ativa
 join public.rr_vinculos v on v.empresa_id=e.empresa_id
 join public.rr_push_dispositivos d on d.user_id=v.user_id
 join public.rr_push_entregas t on t.evento_id=e.id and t.endpoint=d.endpoint
 where e.id=p_evento and e.criado_em>=coalesce(em.atividade_alterada_em,'-infinity'::timestamptz) and d.endpoint=p_endpoint and d.criado_em<=e.criado_em and t.estado='reservado')
$$;
commit;
