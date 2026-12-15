-- Novos cadastros entram INATIVOS (sem acesso aos dados) até um admin liberar.
-- O primeiro usuário do sistema continua virando admin ativo.
create or replace function public.criar_perfil_novo_usuario()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_primeiro boolean := not exists (select 1 from public.perfis);
begin
  insert into public.perfis (id, email, nome, papel, ativo)
  values (
    new.id, new.email,
    coalesce(new.raw_user_meta_data ->> 'nome', split_part(new.email, '@', 1)),
    (case when v_primeiro then 'admin' else 'visualizador' end)::public.papel_usuario,
    v_primeiro
  );
  return new;
end $$;
revoke execute on function public.criar_perfil_novo_usuario() from public, anon, authenticated;

-- O próprio usuário (mesmo inativo) precisa ver o seu perfil para o site mostrar "aguardando liberação"
-- (a policy de perfis já permite id = auth.uid()).
