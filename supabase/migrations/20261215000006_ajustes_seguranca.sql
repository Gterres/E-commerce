-- Ajustes apontados pelo Security Advisor do Supabase
alter function public.num_br(text) set search_path = public;
alter function public.canal_da_loja(text, text) set search_path = public;

-- Visitantes sem login não executam nenhuma função do sistema
revoke execute on function public.meu_papel(), public.pode_editar(), public.eh_admin(),
  public.criar_perfil_novo_usuario() from public, anon;
-- A função do gatilho de cadastro não deve ser chamada pela API
revoke execute on function public.criar_perfil_novo_usuario() from authenticated;
revoke execute on function public.importar_vendas_bling(jsonb, text),
  public.importar_estoque_bling(jsonb, date, text),
  public.importar_estoque_microvix(jsonb, date, text) from public, anon;
grant execute on function public.meu_papel(), public.pode_editar(), public.eh_admin() to authenticated;
grant execute on function public.importar_vendas_bling(jsonb, text),
  public.importar_estoque_bling(jsonb, date, text),
  public.importar_estoque_microvix(jsonb, date, text) to authenticated;
