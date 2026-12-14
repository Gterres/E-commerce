-- =====================================================================
-- Segurança por linha (RLS): todos logados e ativos leem; admin/editor escrevem;
-- só admin gerencia usuários, canais e parâmetros.
-- =====================================================================
alter table public.perfis            enable row level security;
alter table public.canais            enable row level security;
alter table public.mapa_lojas_bling  enable row level security;
alter table public.parametros        enable row level security;
alter table public.uploads           enable row level security;
alter table public.vendas_itens      enable row level security;
alter table public.estoque_bling     enable row level security;
alter table public.estoque_microvix  enable row level security;

-- Perfis
create policy "ver o próprio perfil ou admin vê todos" on public.perfis
  for select to authenticated using (id = auth.uid() or public.eh_admin());
create policy "admin altera perfis" on public.perfis
  for update to authenticated using (public.eh_admin()) with check (public.eh_admin());

-- Leitura geral para usuários ativos
do $$
declare t text;
begin
  foreach t in array array['canais','mapa_lojas_bling','parametros','uploads','vendas_itens','estoque_bling','estoque_microvix'] loop
    execute format('create policy "ler (usuário ativo)" on public.%I for select to authenticated using (public.meu_papel() is not null)', t);
  end loop;
  foreach t in array array['uploads','vendas_itens','estoque_bling','estoque_microvix'] loop
    execute format('create policy "editor/admin escrevem" on public.%I for all to authenticated using (public.pode_editar()) with check (public.pode_editar())', t);
  end loop;
  foreach t in array array['canais','mapa_lojas_bling','parametros'] loop
    execute format('create policy "admin configura" on public.%I for all to authenticated using (public.eh_admin()) with check (public.eh_admin())', t);
  end loop;
end $$;

-- Ninguém anônimo acessa nada
revoke all on all tables in schema public from anon;
