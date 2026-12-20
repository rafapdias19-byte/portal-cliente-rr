-- Fase 12: proteção adicional para versões já existentes.
-- Executar manualmente no SQL Editor do projeto RR após backup e revisão.
-- Não cria a tabela nem modifica registros ou políticas de outras fases.
begin;
alter table public.rr_planejamentos_tributarios enable row level security;
alter table public.rr_planejamentos_tributarios force row level security;
revoke all on public.rr_planejamentos_tributarios from public, anon, authenticated;
grant select on public.rr_planejamentos_tributarios to authenticated;
grant insert (empresa_id, competencia_base, ano, status, versao_motor, premissas, resultados)
 on public.rr_planejamentos_tributarios to authenticated;

-- Políticas restritivas impedem que outra política permissiva amplie o acesso.
drop policy if exists rr12_guard_read on public.rr_planejamentos_tributarios;
create policy rr12_guard_read on public.rr_planejamentos_tributarios
 as restrictive for select to public using (
  auth.uid() is not null and (
   (public.rr_admin() and (auth.jwt()->>'aal')='aal2')
   or (status='publicado' and exists (
    select 1 from public.rr_vinculos v
    where v.user_id=auth.uid() and v.empresa_id::text=rr_planejamentos_tributarios.empresa_id::text
   ))
  )
 );
drop policy if exists rr12_guard_insert on public.rr_planejamentos_tributarios;
create policy rr12_guard_insert on public.rr_planejamentos_tributarios
 as restrictive for insert to public with check (
  auth.uid() is not null and public.rr_admin() and (auth.jwt()->>'aal')='aal2'
  and criado_por=auth.uid() and status in ('rascunho','publicado')
 );
drop policy if exists rr12_guard_update on public.rr_planejamentos_tributarios;
create policy rr12_guard_update on public.rr_planejamentos_tributarios
 as restrictive for update to public using (false) with check (false);
drop policy if exists rr12_guard_delete on public.rr_planejamentos_tributarios;
create policy rr12_guard_delete on public.rr_planejamentos_tributarios
 as restrictive for delete to public using (false);

-- Garantem acesso permitido mesmo sem políticas permissivas anteriores.
drop policy if exists rr12_allowed_read on public.rr_planejamentos_tributarios;
create policy rr12_allowed_read on public.rr_planejamentos_tributarios
 for select to authenticated using (true);
drop policy if exists rr12_allowed_insert on public.rr_planejamentos_tributarios;
create policy rr12_allowed_insert on public.rr_planejamentos_tributarios
 for insert to authenticated with check (true);
commit;

-- Conferência somente leitura (não substitui testes com sessões reais).
select policyname, permissive, roles, cmd, qual, with_check
from pg_policies where schemaname='public' and tablename='rr_planejamentos_tributarios'
order by policyname;
-- Testar: admin AAL2 insere nova versão; cliente vinculado lê somente publicados;
-- cliente não vinculado e anônimo não leem; nenhum usuário comum atualiza/exclui.
