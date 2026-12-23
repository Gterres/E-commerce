-- Busca de produtos vendidos por SKU ou descrição, para a tela Preços (pedido do Gustavo em 23/12/2026).
-- Todas as palavras digitadas precisam aparecer; o SKU exato vem primeiro, depois os que mais venderam.
create or replace function public.buscar_produtos(p_termo text, p_limite int default 12)
returns table (codigo text, descricao text, unidades numeric, ultima_venda date)
language sql stable security invoker set search_path = public as $$
  with termos as (
    select '%' || replace(replace(replace(t, '\', '\\'), '%', '\%'), '_', '\_') || '%' as padrao
    from regexp_split_to_table(btrim(p_termo), '\s+') t
  )
  select v.codigo, (array_agg(v.descricao order by v.data_emissao desc))[1],
         sum(v.quantidade), max(v.data_emissao)::date
  from vendas_itens v
  where v.codigo <> '' and btrim(p_termo) <> ''
    and not exists (select 1 from termos where (v.codigo || ' ' || coalesce(v.descricao, '')) not ilike padrao)
  group by v.codigo
  order by (v.codigo = btrim(p_termo)) desc, sum(v.quantidade) desc, v.codigo
  limit least(greatest(p_limite, 1), 50)
$$;

revoke execute on function public.buscar_produtos(text, int) from public, anon;
grant execute on function public.buscar_produtos(text, int) to authenticated;
