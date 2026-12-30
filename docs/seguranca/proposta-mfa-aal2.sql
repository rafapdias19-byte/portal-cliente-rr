-- RR Contabilidade | proposta de reforco MFA AAL2
-- NAO executar em producao antes de validar o novo fluxo de cadastro e login MFA.
-- Aplicar apenas em ambiente isolado ou durante a liberacao coordenada.
-- Preserva as politicas permissivas, os vinculos e as permissoes existentes.
begin;

create or replace function public.rr_acesso(empresa text)
returns boolean language sql stable security definer set search_path to ''
as $function$
 select coalesce((select auth.jwt()->>'aal')='aal2',false)
 and (select auth.uid()) is not null
 and exists(select 1 from public.rr_empresas e where e.id::text=empresa
 and (public.rr_admin() or exists(select 1 from public.rr_vinculos v
 where v.empresa_id=e.id and v.user_id=(select auth.uid()))))
$function$;

create policy rr_mfa_aal2_guard on public.rr_comunicados
as restrictive for all to public
using (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2')) with check (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2'));

create policy rr_mfa_aal2_guard on public.rr_documentos
as restrictive for all to public
using (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2')) with check (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2'));

create policy rr_mfa_aal2_guard on public.rr_dre
as restrictive for all to public
using (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2')) with check (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2'));

create policy rr_mfa_aal2_guard on public.rr_empresas
as restrictive for all to public
using (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2')) with check (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2'));

create policy rr_mfa_aal2_guard on public.rr_mensagens_clientes
as restrictive for all to public
using (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2')) with check (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2'));

create policy rr_mfa_aal2_guard on public.rr_notificacoes_leituras
as restrictive for all to public
using (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2')) with check (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2'));

create policy rr_mfa_aal2_guard on public.rr_obrigacoes
as restrictive for all to public
using (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2')) with check (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2'));

create policy rr_mfa_aal2_guard on public.rr_orcamentos
as restrictive for all to public
using (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2')) with check (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2'));

create policy rr_mfa_aal2_guard on public.rr_planejamentos_tributarios
as restrictive for all to public
using (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2')) with check (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2'));

create policy rr_mfa_aal2_guard on public.rr_vinculos
as restrictive for all to public
using (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2')) with check (((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2'));

-- Nao altera acesso a outros buckets.
create policy rr_documentos_mfa_aal2_guard on storage.objects
as restrictive for all to public
using (bucket_id <> 'rr-documentos' or ((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2'))
with check (bucket_id <> 'rr-documentos' or ((select auth.uid()) is not null and (select auth.jwt()->>'aal') = 'aal2'));

commit;

-- Reversao, executar separadamente apenas se necessaria:
-- begin;
-- drop policy rr_mfa_aal2_guard on public.rr_comunicados;
-- drop policy rr_mfa_aal2_guard on public.rr_documentos;
-- drop policy rr_mfa_aal2_guard on public.rr_dre;
-- drop policy rr_mfa_aal2_guard on public.rr_empresas;
-- drop policy rr_mfa_aal2_guard on public.rr_mensagens_clientes;
-- drop policy rr_mfa_aal2_guard on public.rr_notificacoes_leituras;
-- drop policy rr_mfa_aal2_guard on public.rr_obrigacoes;
-- drop policy rr_mfa_aal2_guard on public.rr_orcamentos;
-- drop policy rr_mfa_aal2_guard on public.rr_planejamentos_tributarios;
-- drop policy rr_mfa_aal2_guard on public.rr_vinculos;
-- drop policy rr_documentos_mfa_aal2_guard on storage.objects;
-- create or replace function public.rr_acesso(empresa text)
-- returns boolean language sql stable security definer set search_path to ''
-- as $function$ select exists(select 1 from public.rr_empresas e where e.id::text=empresa
-- and (public.rr_admin() or exists(select 1 from public.rr_vinculos v
-- where v.empresa_id=e.id and v.user_id=(select auth.uid())))) $function$;
-- commit;
