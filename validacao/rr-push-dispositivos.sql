-- Fase 6.1: proposta para validação, não aplicada em produção.
-- Endpoint e chaves de inscrição são dados privados; nunca enviar para logs.
begin;
create table public.rr_push_dispositivos (
  endpoint text primary key check (length(endpoint) between 20 and 2048 and endpoint like 'https://%'),
  user_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  p256dh text not null check (p256dh ~ '^[A-Za-z0-9_-]{87}$'),
  auth text not null check (auth ~ '^[A-Za-z0-9_-]{22}$'),
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
create index rr_push_dispositivos_usuario on public.rr_push_dispositivos(user_id);
alter table public.rr_push_dispositivos enable row level security;
revoke all on public.rr_push_dispositivos from public, anon, authenticated;
grant select, insert, update, delete on public.rr_push_dispositivos to authenticated;
grant select, delete on public.rr_push_dispositivos to service_role;
create policy rr_push_select on public.rr_push_dispositivos for select to authenticated
  using (user_id = (select auth.uid()));
create policy rr_push_insert on public.rr_push_dispositivos for insert to authenticated
  with check (user_id = (select auth.uid()) and (select auth.jwt()->>'aal') = 'aal2'
    and exists (select 1 from public.rr_vinculos v where v.user_id = (select auth.uid())));
create policy rr_push_update on public.rr_push_dispositivos for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()) and (select auth.jwt()->>'aal') = 'aal2'
    and exists (select 1 from public.rr_vinculos v where v.user_id = (select auth.uid())));
create policy rr_push_delete on public.rr_push_dispositivos for delete to authenticated
  using (user_id = (select auth.uid()));
commit;
-- O futuro remetente deve revalidar vínculo atual por evento, aplicar lista de
-- origens HTTPS de push permitidas (sem redirects), deduplicar, limitar taxa e
-- remover inscrições expiradas (HTTP 404/410). Não enviar detalhes contábeis.
