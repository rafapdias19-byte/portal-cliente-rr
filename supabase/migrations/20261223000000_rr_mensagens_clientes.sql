-- Executar primeiro em homologação. Não altera tabelas das fases 1 a 12.
begin;
create table public.rr_mensagens_clientes (
 id uuid primary key default gen_random_uuid(),
 empresa_id uuid not null references public.rr_empresas(id),
 remetente_id uuid not null default auth.uid(),
 remetente_email text default (auth.jwt()->>'email'),
 assunto text not null check (length(btrim(assunto)) between 1 and 150),
 mensagem text not null check (length(btrim(mensagem)) between 1 and 3000),
 criado_em timestamptz not null default now()
);
alter table public.rr_mensagens_clientes enable row level security;
revoke all on public.rr_mensagens_clientes from public, anon, authenticated;
grant select on public.rr_mensagens_clientes to authenticated;
grant insert (empresa_id, assunto, mensagem) on public.rr_mensagens_clientes to authenticated;
create policy rr_msg_select on public.rr_mensagens_clientes for select to authenticated
using (public.rr_admin() or (remetente_id=auth.uid() and exists (
 select 1 from public.rr_vinculos v where v.user_id=auth.uid() and v.empresa_id=rr_mensagens_clientes.empresa_id
)));
create policy rr_msg_insert on public.rr_mensagens_clientes for insert to authenticated
with check (remetente_id=auth.uid() and exists (
 select 1 from public.rr_vinculos v where v.user_id=auth.uid() and v.empresa_id=rr_mensagens_clientes.empresa_id
));
create index rr_msg_empresa_data on public.rr_mensagens_clientes(empresa_id,criado_em desc);
create index rr_msg_remetente_data on public.rr_mensagens_clientes(remetente_id,criado_em desc);
commit;
