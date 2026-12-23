-- Reposição: unidades vendidas nos últimos 90 e 30 dias por SKU (pedido do Gustavo em 23/12/2026).
-- Os dias contam até a data do estoque Bling, incluindo ela.
-- FULL e Amazon FBA ficam de fora: saem do estoque do Mercado Livre/Amazon, não do que é reposto aqui.
create or replace view public.v_reposicao with (security_invoker = true) as
with p as (
  select (select valor from public.parametros where chave = 'estoque_maximo_sku')     as maximo,
         (select valor from public.parametros where chave = 'meses_venda_reposicao')  as meses
), ref as (
  select max(data_referencia) as dia from public.estoque_bling
), b as (
  select * from public.estoque_bling
  where data_referencia = (select dia from ref)
), m as (
  select * from public.estoque_microvix
  where data_referencia = (select max(data_referencia) from public.estoque_microvix)
), v as (
  select codigo, sum(quantidade) as vendas_90d,
         sum(quantidade) filter (where data_emissao >= (select dia from ref) - 29) as vendas_30d
  from public.vendas_itens
  where data_emissao >= (select dia from ref) - 89 and data_emissao < (select dia from ref) + 1
    and canal not in ('FULL', 'Amazon FBA Classic (Fulfillment)')
  group by codigo
)
select b.codigo, b.produto, m.tipo_produto, b.quantidade as saldo_bling, b.data_ultima_venda,
       p.maximo - b.quantidade as necessario,
       coalesce(m.saldo, 0)    as saldo_microvix,
       case when coalesce(m.saldo, 0) >= p.maximo - b.quantidade then p.maximo - b.quantidade else 0 end as transferir,
       case when m.codigo is null then 'Sem saldo no Microvix'
            when m.saldo < p.maximo - b.quantidade then 'Saldo insuficiente no Microvix'
            else 'Repor' end as status,
       b.data_referencia,
       coalesce(v.vendas_90d, 0) as vendas_90d,
       coalesce(v.vendas_30d, 0) as vendas_30d
from b cross join p
left join m on m.codigo = b.codigo
left join v on v.codigo = b.codigo
where b.codigo is not null
  and b.quantidade < p.maximo
  and b.data_ultima_venda >= (b.data_referencia - make_interval(months => p.meses::int))::date;
