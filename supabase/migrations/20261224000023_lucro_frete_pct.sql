-- Lucro: frete também em % da venda (o Gustavo passou o do Mercado Livre assim em 24/12/2026).
-- Basta um dos dois fretes; com os dois preenchidos, eles se somam.
alter table public.taxas_canais add column frete_pct numeric(5,2) check (frete_pct between 0 and 100);
comment on column public.taxas_canais.frete_pct is 'Frete médio que a Customic paga, em % da venda sem o frete cobrado do cliente.';
comment on table public.taxas_canais is 'Custos médios de venda por canal. Comissão e frete em % incidem na venda sem o frete; imposto e anúncios, na venda total.';

create or replace function public.painel_lucro(p_inicio date, p_fim date) returns jsonb
language sql stable security invoker set search_path = public as $$
with lib as (
  select coalesce((select valor = 1 from parametros where chave = 'lucro_liberado'), false) as ok
), itens as (
  select v.numero, v.serie, v.codigo, v.descricao, v.canal, v.data_emissao, v.quantidade, v.total,
         c.custo * v.quantidade as custo,
         t.comissao_pct / 100 * (v.total - v.frete) + t.taxa_peca * v.quantidade as comissao,
         case when t.frete_pct is not null or t.frete_pedido is not null then
           coalesce(t.frete_pct, 0) / 100 * (v.total - v.frete)
           + coalesce(t.frete_pedido, 0) * v.quantidade / nullif(sum(v.quantidade) over (partition by v.numero, v.serie), 0) end as frete,
         t.imposto_pct / 100 * v.total as imposto,
         t.anuncios_pct / 100 * v.total as anuncios
  from vendas_itens v
  left join custos_produtos c on c.codigo = v.codigo
  left join taxas_canais t on t.canal = v.canal
  where v.data_emissao >= p_inicio and v.data_emissao < p_fim + 1
), calc as (
  select *, total - custo - comissao - frete - imposto - anuncios as lucro from itens
), bling as (   -- último custo que veio numa nota, só para consulta
  select distinct on (codigo) codigo, preco_custo from vendas_itens
  where preco_custo > 0 order by codigo, data_emissao desc
), por_canal as (
  select canal, sum(total) faturamento, count(distinct (numero, serie)) pedidos, sum(quantidade) unidades,
         count(distinct codigo) filter (where custo is null) produtos_sem_custo,
         sum(custo) custo, sum(comissao) comissao, sum(frete) frete, sum(imposto) imposto, sum(anuncios) anuncios,
         case when count(lucro) = count(*) then sum(lucro) end lucro
  from calc group by 1
), por_produto as (
  select codigo, max(descricao) produto, sum(quantidade) unidades, sum(total) faturamento,
         case when count(lucro) = count(*) then sum(lucro) end lucro
  from calc group by 1
)
select jsonb_build_object(
  'liberado', (select ok from lib),
  'ultima_venda', (select max(data_emissao)::date from vendas_itens),
  'canais', (select coalesce(jsonb_agg(x order by x.faturamento desc, x.canal), '[]') from (
      select p.canal, p.faturamento, p.pedidos, p.unidades, p.produtos_sem_custo,
             t.comissao_pct, t.taxa_peca, t.frete_pct, t.frete_pedido, t.imposto_pct, t.anuncios_pct,
             case when lib.ok and p.lucro is not null then jsonb_build_object('custo', p.custo, 'comissao', p.comissao,
               'frete', p.frete, 'imposto', p.imposto, 'anuncios', p.anuncios, 'lucro', p.lucro) end as resultado
      from por_canal p cross join lib left join taxas_canais t on t.canal = p.canal) x),
  'produtos', (select coalesce(jsonb_agg(x order by x.faturamento desc, x.codigo), '[]') from (
      select p.codigo, p.produto, p.unidades, p.faturamento, b.preco_custo as custo_bling, c.custo,
             case when lib.ok then p.lucro end as lucro
      from por_produto p cross join lib
      left join bling b on b.codigo = p.codigo
      left join custos_produtos c on c.codigo = p.codigo) x))
$$;
