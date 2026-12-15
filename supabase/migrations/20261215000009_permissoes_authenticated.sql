-- O projeto do Supabase não concede acesso automático às tabelas novas para usuários logados.
-- Sem isso, o site não lê nem o próprio perfil (aparecia "Acesso pendente").
-- A segurança por linha (RLS) continua decidindo o que cada papel pode ver/alterar.
grant usage on schema public to authenticated;
grant select on all tables in schema public to authenticated;
grant insert, update, delete on public.uploads, public.vendas_itens, public.estoque_bling, public.estoque_microvix,
  public.canais, public.mapa_lojas_bling, public.parametros to authenticated;
grant update on public.perfis to authenticated;
grant usage, select on all sequences in schema public to authenticated;
alter default privileges in schema public grant select on tables to authenticated;
alter default privileges in schema public grant usage, select on sequences to authenticated;
