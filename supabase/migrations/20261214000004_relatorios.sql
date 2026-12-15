-- =====================================================================
-- Visões para os painéis (vendas/faturamento e reposição)
-- =====================================================================

-- Faturamento por dia e canal
create or replace view public.v_faturamento_diario with (security_invoker = true) as
select data_emissao::date as dia, canal,
       count(distinct (numero, serie)) as pedidos,
       sum(quantidade)                 as unidades,
       sum(total)                      as faturamento,
       sum(preco_custo * quantidade)   as custo
from public.vendas_itens
group by 1, 2;

-- Um pedido por linha (soma dos itens da nota)
create or replace view public.v_pedidos with (security_invoker = true) as
select numero, serie, min(data_emissao) as data_emissao, min(canal) as canal, min(cliente) as cliente,
       min(uf) as uf, count(*) as itens, sum(quantidade) as unidades, sum(total) as valor_total_pedido
from public.vendas_itens
group by numero, serie;

-- Vendas por produto
create or replace view public.v_vendas_produto with (security_invoker = true) as
select codigo, max(descricao) as descricao, canal, data_emissao::date as dia,
       sum(quantidade) as unidades, sum(total) as faturamento
from public.vendas_itens
group by codigo, canal, data_emissao::date;

-- Reposição: Bling -> até estoque_maximo_sku, só SKU com venda nos últimos N meses,
-- e só se o Microvix cobre a quantidade completa (regras de 14/12/2026)
create or replace view public.v_reposicao with (security_invoker = true) as
with p as (
  select (select valor from public.parametros where chave = 'estoque_maximo_sku')     as maximo,
         (select valor from public.parametros where chave = 'meses_venda_reposicao')  as meses
), b as (
  select * from public.estoque_bling
  where data_referencia = (select max(data_referencia) from public.estoque_bling)
), m as (
  select * from public.estoque_microvix
  where data_referencia = (select max(data_referencia) from public.estoque_microvix)
)
select b.codigo, b.produto, m.tipo_produto, b.quantidade as saldo_bling, b.data_ultima_venda,
       p.maximo - b.quantidade as necessario,
       coalesce(m.saldo, 0)    as saldo_microvix,
       case when coalesce(m.saldo, 0) >= p.maximo - b.quantidade then p.maximo - b.quantidade else 0 end as transferir,
       case when m.codigo is null then 'Sem saldo no Microvix'
            when m.saldo < p.maximo - b.quantidade then 'Saldo insuficiente no Microvix'
            else 'Repor' end as status,
       b.data_referencia
from b cross join p
left join m on m.codigo = b.codigo
where b.codigo is not null
  and b.quantidade < p.maximo
  and b.data_ultima_venda >= (b.data_referencia - make_interval(months => p.meses::int))::date;
