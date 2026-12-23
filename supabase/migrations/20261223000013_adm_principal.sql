-- Adm principal: conta única acima dos administradores.
-- Administradores cuidam de editores e visualizadores e podem criar ou promover administradores.
-- Só o Adm principal troca a senha, bloqueia ou rebaixa um administrador, e ninguém altera o acesso dele.

alter table public.perfis add column principal boolean not null default false;
alter table public.perfis add constraint principal_e_admin_ativo check (not principal or (papel = 'admin' and ativo));
create unique index perfis_um_principal on public.perfis (principal) where principal;
comment on column public.perfis.principal is 'Adm principal (só um). Definido por SQL; não muda pelo site.';

-- O administrador mais antigo é o dono do sistema
update public.perfis set principal = true
where id = (select id from public.perfis where papel = 'admin' and ativo order by criado_em limit 1);

create or replace function public.eh_principal()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.perfis where id = auth.uid() and ativo and principal)
$$;

-- Fica no banco (e não só no site) para valer também em chamadas diretas à API
create or replace function public.proteger_perfis()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;  -- manutenção pelo SQL Editor
  if new.id <> old.id or new.principal <> old.principal then
    raise exception 'Esse dado não pode ser alterado pelo site';
  end if;
  if old.principal and (new.papel <> old.papel or new.ativo <> old.ativo) then
    raise exception 'O acesso do Adm principal não pode ser alterado';
  end if;
  if old.papel = 'admin' and new is distinct from old and not public.eh_principal() then
    raise exception 'Só o Adm principal pode alterar um administrador';
  end if;
  return new;
end $$;

create trigger ao_alterar_perfil
  before update on public.perfis
  for each row execute function public.proteger_perfis();

-- Usada pela Edge Function alterar-senha, chamada em nome de quem está logado
create or replace function public.pode_alterar_senha(p_usuario uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.eh_admin() and exists (
    select 1 from public.perfis
    where id = p_usuario and id <> auth.uid() and not principal
      and (papel <> 'admin' or public.eh_principal())
  )
$$;

-- Numa instalação nova, o primeiro usuário já nasce Adm principal
create or replace function public.criar_perfil_novo_usuario()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_primeiro boolean := not exists (select 1 from public.perfis);
begin
  insert into public.perfis (id, email, nome, papel, ativo, principal)
  values (
    new.id, new.email,
    coalesce(new.raw_user_meta_data ->> 'nome', split_part(new.email, '@', 1)),
    (case when v_primeiro then 'admin' else 'visualizador' end)::public.papel_usuario,
    v_primeiro, v_primeiro
  );
  return new;
end $$;

revoke execute on function public.eh_principal(), public.pode_alterar_senha(uuid), public.proteger_perfis(),
  public.criar_perfil_novo_usuario() from public, anon, authenticated;
grant execute on function public.eh_principal(), public.pode_alterar_senha(uuid) to authenticated;
