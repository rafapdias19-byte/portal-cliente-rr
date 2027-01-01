-- RR: staging only. Review and test before applying to production.
-- Requer proposta de atividade previamente aplicada no ambiente isolado.
begin;
create table public.rr_convites (
 id uuid primary key default gen_random_uuid(),
 empresa_id uuid not null references public.rr_empresas(id) on delete cascade,
 nome text not null check (char_length(nome) between 1 and 150),
 email text not null check (email=lower(btrim(email)) and char_length(email) between 3 and 254),
 criado_por uuid not null references auth.users(id),
 criado_em timestamptz not null default now(),
 expira_em timestamptz not null default (now()+interval '7 days'),
 estado text not null default 'pendente' check (estado in ('pendente','aceito','revogado')),
 aceito_por uuid references auth.users(id),
 aceito_em timestamptz,
 unique (empresa_id,email)
);
alter table public.rr_convites enable row level security;
revoke all on public.rr_convites from public,anon,authenticated;
grant select,insert,update on public.rr_convites to authenticated;
create policy rr_convites_admin_select on public.rr_convites for select to authenticated using ((select public.rr_admin()));
-- Writes exclusively via checked RPCs; no table write policies.
revoke insert,update on public.rr_convites from authenticated;

create function public.rr_convite_preparar(p_empresa uuid,p_nome text,p_email text)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid; v_email text:=lower(btrim(p_email)); v_nome text:=btrim(p_nome);
begin
 if auth.uid() is null or public.rr_admin() is distinct from true then raise exception 'Acesso negado' using errcode='42501'; end if;
 if v_email is null or length(v_email)>254 or v_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' or v_nome is null or length(v_nome) not between 1 and 150 then raise exception 'Dados invalidos'; end if;
 perform 1 from public.rr_empresas where id=p_empresa and ativa for share;
 if not found then raise exception 'Empresa invalida ou inativa'; end if;
 if exists(select 1 from auth.users u join public.rr_admins a on a.user_id=u.id where lower(u.email)=v_email) then raise exception 'Conta administrativa'; end if;
 if exists(select 1 from auth.users u join public.rr_vinculos v on v.user_id=u.id where lower(u.email)=v_email and v.empresa_id=p_empresa) then raise exception 'Cliente ja vinculado'; end if;
 insert into public.rr_convites(empresa_id,nome,email,criado_por,criado_em,expira_em) values(p_empresa,v_nome,v_email,auth.uid(),clock_timestamp(),clock_timestamp()+interval '7 days')
 on conflict(empresa_id,email) do update set nome=excluded.nome,criado_por=excluded.criado_por,criado_em=excluded.criado_em,expira_em=excluded.expira_em,estado='pendente',aceito_por=null,aceito_em=null
 
 returning id into v_id;
 if v_id is null then raise exception 'Convite nao preparado'; end if;
 return v_id;
end; $$;
revoke all on function public.rr_convite_preparar(uuid,text,text) from public,anon,authenticated;
grant execute on function public.rr_convite_preparar(uuid,text,text) to authenticated;

create function public.rr_convite_conta(p_id uuid)
returns text language plpgsql stable security definer set search_path='' as $$
declare v_email text; v_status text;
begin
 if auth.uid() is null or public.rr_admin() is distinct from true then raise exception 'Acesso negado' using errcode='42501'; end if;
 select i.email into v_email from public.rr_convites i join public.rr_empresas e on e.id=i.empresa_id
 where i.id=p_id and i.estado='pendente' and i.expira_em>now() and e.ativa
 and i.criado_em>=coalesce(e.atividade_alterada_em,'-infinity'::timestamptz);
 if v_email is null then raise exception 'Convite invalido'; end if;
 select case when email_confirmed_at is not null then 'confirmada' else 'nao_confirmada' end into v_status from auth.users where lower(email)=v_email;
 return coalesce(v_status,'nova');
end; $$;
revoke all on function public.rr_convite_conta(uuid) from public,anon,authenticated;
grant execute on function public.rr_convite_conta(uuid) to authenticated;

create function public.rr_convite_revogar(p_id uuid,p_empresa uuid)
returns boolean language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or public.rr_admin() is distinct from true then raise exception 'Acesso negado' using errcode='42501'; end if;
 update public.rr_convites set estado='revogado' where id=p_id and empresa_id=p_empresa and estado='pendente';
 return found;
end; $$;
revoke all on function public.rr_convite_revogar(uuid,uuid) from public,anon,authenticated;
grant execute on function public.rr_convite_revogar(uuid,uuid) to authenticated;

create function public.rr_convite_aceitar()
returns integer language plpgsql security definer set search_path='' as $$
declare v_email text; v_row record; v_count integer:=0;
begin
 if auth.uid() is null then raise exception 'Acesso negado' using errcode='42501'; end if;
 if exists(select 1 from public.rr_admins where user_id=auth.uid()) then return 0; end if;
 select lower(email) into v_email from auth.users where id=auth.uid() and email_confirmed_at is not null and coalesce(encrypted_password,'')<>'';
 if v_email is null then return 0; end if;
 for v_row in select i.id,i.empresa_id from public.rr_convites i join public.rr_empresas e on e.id=i.empresa_id
 where i.email=v_email and i.estado='pendente' and i.expira_em>now() and e.ativa
 and i.criado_em>=coalesce(e.atividade_alterada_em,'-infinity'::timestamptz)
 order by e.id,i.id for update of i for share of e loop
  insert into public.rr_vinculos(user_id,empresa_id) values(auth.uid(),v_row.empresa_id) on conflict(user_id,empresa_id) do nothing;
  update public.rr_convites set estado='aceito',aceito_por=auth.uid(),aceito_em=now() where id=v_row.id;
  v_count:=v_count+1;
 end loop;
 return v_count;
end; $$;
revoke all on function public.rr_convite_aceitar() from public,anon,authenticated;
grant execute on function public.rr_convite_aceitar() to authenticated;

-- Permit linked clients to subscribe at AAL1 without altering administrative access.
alter policy rr_push_insert on public.rr_push_dispositivos with check (
 user_id=(select auth.uid()) and exists(select 1 from public.rr_vinculos v where v.user_id=(select auth.uid()))
 and not exists(select 1 from public.rr_admins a where a.user_id=(select auth.uid()))
);
alter policy rr_push_update on public.rr_push_dispositivos with check (
 user_id=(select auth.uid()) and exists(select 1 from public.rr_vinculos v where v.user_id=(select auth.uid()))
 and not exists(select 1 from public.rr_admins a where a.user_id=(select auth.uid()))
);
commit;
