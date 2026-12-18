-- Fase 7: DRE gerencial por empresa/competência. Executar em homologação primeiro.
-- Pré-requisitos: rr_empresas.id text, rr_admin() exige AAL2 e rr_acesso(text).
begin;
create table public.rr_dre (
 empresa_id text not null references public.rr_empresas(id),
 competencia date not null check (extract(day from competencia)=1),
 receita numeric(14,2) not null check (receita>=0),
 deducoes numeric(14,2) not null check (deducoes>=0),
 custos numeric(14,2) not null check (custos>=0),
 despesas numeric(14,2) not null check (despesas>=0),
 outras_receitas numeric(14,2) not null check (outras_receitas>=0),
 outras_despesas numeric(14,2) not null check (outras_despesas>=0),
 irpj_csll numeric(14,2) not null check (irpj_csll>=0),
 status text not null default 'rascunho' check (status in ('rascunho','publicado')),
 atualizado_em timestamptz not null default now(),
 primary key (empresa_id,competencia)
);
alter table public.rr_dre enable row level security;
revoke all on public.rr_dre from public, anon, authenticated;
grant select,insert,update on public.rr_dre to authenticated;
create policy rr7_select on public.rr_dre for select to authenticated
using (public.rr_admin() or (status='publicado' and public.rr_acesso(empresa_id)));
create policy rr7_insert on public.rr_dre for insert to authenticated
with check (public.rr_admin() and public.rr_acesso(empresa_id));
create policy rr7_update on public.rr_dre for update to authenticated
using (public.rr_admin() and public.rr_acesso(empresa_id))
with check (public.rr_admin() and public.rr_acesso(empresa_id));
create function public.rr7_touch() returns trigger language plpgsql set search_path='' as $$
begin
 new.atualizado_em=now(); return new;
end $$;
create trigger rr7_touch before insert or update on public.rr_dre for each row execute function public.rr7_touch();
revoke all on function public.rr7_touch() from public, anon, authenticated;
commit;
