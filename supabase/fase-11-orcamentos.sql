-- Fase 11: versões imutáveis de orçamento. Executar no SQL Editor do projeto RR.
begin;
create table if not exists public.rr_orcamentos (
 id uuid primary key default gen_random_uuid(),
 empresa_id uuid not null references public.rr_empresas(id),
 competencia_base date not null check (extract(day from competencia_base)=1),
 cenario text not null check (cenario in ('Pessimista','Realista','Otimista')),
 status text not null check (status in ('rascunho','publicado')),
 receita_base bigint not null check (receita_base between 1 and 99999999999999),
 crescimento numeric(5,2) not null check (crescimento between -99 and 100),
 deducoes numeric(5,2) not null check (deducoes between 0 and 100),
 custos numeric(5,2) not null check (custos between 0 and 100),
 despesas bigint not null check (despesas between 0 and 99999999999999),
 outras_receitas bigint not null check (outras_receitas between 0 and 99999999999999),
 outras_despesas bigint not null check (outras_despesas between 0 and 99999999999999),
 irpj_csll bigint not null check (irpj_csll between 0 and 99999999999999),
 meta bigint not null check (meta between 0 and 99999999999999),
 criado_em timestamptz not null default now(),
 criado_por uuid not null default auth.uid()
);
comment on table public.rr_orcamentos is 'Versões de orçamento RR; valores monetários em centavos.';
create index if not exists rr_orcamentos_empresa_data on public.rr_orcamentos(empresa_id, criado_em desc);
alter table public.rr_orcamentos enable row level security;
alter table public.rr_orcamentos force row level security;
revoke all on public.rr_orcamentos from public, anon, authenticated;
grant select on public.rr_orcamentos to authenticated;
grant insert (empresa_id,competencia_base,cenario,status,receita_base,crescimento,deducoes,custos,despesas,outras_receitas,outras_despesas,irpj_csll,meta) on public.rr_orcamentos to authenticated;
drop policy if exists rr11_read on public.rr_orcamentos;
create policy rr11_read on public.rr_orcamentos for select to authenticated using (
 public.rr_admin() OR (status='publicado' AND exists (
 select 1 from public.rr_vinculos v where v.empresa_id::text=rr_orcamentos.empresa_id::text and v.user_id=auth.uid()
 ))
);
drop policy if exists rr11_insert on public.rr_orcamentos;
create policy rr11_insert on public.rr_orcamentos for insert to authenticated with check (
 public.rr_admin() AND (auth.jwt()->>'aal')='aal2' AND criado_por=auth.uid()
);
commit;
-- Validar: administrador MFA pode inserir; cliente vinculado lê somente publicados;
-- cliente sem vínculo e anon não leem; authenticated não altera nem exclui versões.
