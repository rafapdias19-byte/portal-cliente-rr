-- Proposta de validação. Não executar em produção sem aprovação e testes.
begin;
create or replace function public.rr_gestao_empresa_teste_diagnostico(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.rr_empresas%rowtype;
  d record;
  n bigint;
  total bigint := 0;
  itens jsonb := '[]'::jsonb;
  revisao boolean := false;
begin
  if auth.uid() is null or (auth.jwt()->>'aal') is distinct from 'aal2'
     or public.rr_admin() is distinct from true then
    raise exception 'Acesso negado' using errcode='42501';
  end if;
  select * into v from public.rr_empresas where id=p_id;
  if not found or v.ambiente_teste is distinct from true or v.cnpj is not null then
    raise exception 'Cadastro não elegível para exclusão de teste' using errcode='22023';
  end if;
  for d in
    select ns.nspname as esquema, cl.relname as tabela, a.attname as coluna,
           pg_catalog.cardinality(c.conkey) as ncol, b.attname as refcol
    from pg_catalog.pg_constraint c
    join pg_catalog.pg_class cl on cl.oid=c.conrelid
    join pg_catalog.pg_namespace ns on ns.oid=cl.relnamespace
    join pg_catalog.pg_attribute a on a.attrelid=c.conrelid and a.attnum=c.conkey[1]
    join pg_catalog.pg_attribute b on b.attrelid=c.confrelid and b.attnum=c.confkey[1]
    where c.contype='f' and c.confrelid='public.rr_empresas'::pg_catalog.regclass
    order by ns.nspname, cl.relname, a.attname
  loop
    if d.ncol<>1 or d.refcol<>'id' then
      revisao := true;
      continue;
    end if;
    execute pg_catalog.format('select count(*) from %I.%I where %I = $1',d.esquema,d.tabela,d.coluna) into n using p_id;
    if n>0 then
      total := total+n;
      itens := itens || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object('origem',d.esquema||'.'||d.tabela,'quantidade',n));
    end if;
  end loop;
  select count(*) into n from storage.objects where bucket_id='rr-documentos' and pg_catalog.split_part(name,'/',1)=p_id::text;
  if n>0 then
    total := total+n;
    itens := itens || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object('origem','storage.rr-documentos','quantidade',n));
  end if;
  return pg_catalog.jsonb_build_object('itens',itens,'total',total,'revisao_manual',revisao,'sem_vinculos',total=0 and not revisao);
end;
$$;
revoke all on function public.rr_gestao_empresa_teste_diagnostico(uuid) from public, anon, authenticated;
grant execute on function public.rr_gestao_empresa_teste_diagnostico(uuid) to authenticated;
commit;
