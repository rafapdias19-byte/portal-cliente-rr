-- PROPOSTA PARA AMBIENTE DE TESTE. Não executar em produção sem validação.
-- Permite cadastro do próprio dispositivo a cliente autenticado e vinculado.
begin;
alter policy rr_push_insert on public.rr_push_dispositivos
with check (
  user_id = (select auth.uid())
  and exists (select 1 from public.rr_vinculos v where v.user_id = (select auth.uid()))
);
alter policy rr_push_update on public.rr_push_dispositivos
using (user_id = (select auth.uid()))
with check (
  user_id = (select auth.uid())
  and exists (select 1 from public.rr_vinculos v where v.user_id = (select auth.uid()))
);
commit;
-- Validar com AAL1 vinculado, AAL1 não vinculado, anônimo e tentativa
-- de registrar endpoint com user_id de outra conta.
-- Não altera as políticas de MFA administrativo.
