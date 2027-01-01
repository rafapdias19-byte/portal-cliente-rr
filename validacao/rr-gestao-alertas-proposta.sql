-- Proposta isolada: executar somente depois da homologacao e autorizacao.
-- rr_acesso(text) e a fonte de autorizacao: na versao com atividade, rejeita empresas inativas.
-- Nao altera MFA administrativo, grants, SELECT, DELETE, fila ou remetente.
begin;
alter policy rr_push_insert on public.rr_push_dispositivos
with check (
  user_id = (select auth.uid())
  and (select auth.jwt()->>'aal') in ('aal1','aal2')
  and coalesce((select auth.jwt()->>'is_anonymous'),'false') = 'false'
  and not exists (select 1 from public.rr_admins a where a.user_id = (select auth.uid()))
  and exists (select 1 from public.rr_vinculos v
    where v.user_id = (select auth.uid()) and public.rr_acesso(v.empresa_id::text))
);
alter policy rr_push_update on public.rr_push_dispositivos
using (user_id = (select auth.uid()))
with check (
  user_id = (select auth.uid())
  and (select auth.jwt()->>'aal') in ('aal1','aal2')
  and coalesce((select auth.jwt()->>'is_anonymous'),'false') = 'false'
  and not exists (select 1 from public.rr_admins a where a.user_id = (select auth.uid()))
  and exists (select 1 from public.rr_vinculos v
    where v.user_id = (select auth.uid()) and public.rr_acesso(v.empresa_id::text))
);
commit;
