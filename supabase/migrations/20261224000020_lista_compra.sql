-- Alertas e lista de compra (pedido do Gustavo em 24/12/2026).
-- Uma linha por SKU vendido nos 90 dias até a data do estoque Bling, com os saldos e a situação dele.
-- campeao: SKUs que somam 80% do faturamento desses 90 dias fora de FULL e Amazon FBA, que não saem do estoque do Bling.
-- vendas_90d e vendas_30d somam todos os canais, como na Reposição.
create or replace view public.v_lista_compra with (security_invoker = true) as
with ref as (
  select (select max(data_referencia) from public.estoque_bling)    as dia,
         (select max(data_referencia) from public.estoque_microvix) as dia_microvix
), v as (
  select i.codigo, max(i.descricao) as descricao, max(i.data_emissao)::date as ultima_venda,
         sum(i.quantidade) as vendas_90d,
         coalesce(sum(i.quantidade) filter (where i.data_emissao >= ref.dia - 29), 0) as vendas_30d,
         coalesce(sum(i.total) filter (where c.canal_principal is null), 0) as faturamento
  from public.vendas_itens i join public.canais c on c.nome = i.canal cross join ref
  where i.data_emissao >= ref.dia - 89 and i.data_emissao < ref.dia + 1 and i.codigo <> ''
  group by i.codigo
), curva as (
  select v.*, sum(faturamento) over (order by faturamento desc, codigo) - faturamento as acumulado_antes,
         sum(faturamento) over () as faturamento_geral
  from v where vendas_90d > 0
), b as (
  select codigo, max(produto) as produto, sum(quantidade) as saldo
  from public.estoque_bling where data_referencia = (select dia from ref) and codigo <> '' group by codigo
), m as (
  select codigo, nome, saldo from public.estoque_microvix
  where data_referencia = (select dia_microvix from ref)
)
select c.codigo, coalesce(b.produto, m.nome, c.descricao) as produto,
       c.faturamento > 0 and c.acumulado_antes < 0.8 * c.faturamento_geral as campeao,
       case when coalesce(b.saldo, 0) > 0 then 'Com saldo'
            when coalesce(m.saldo, 0) <= 0 then 'Comprar'
            when b.codigo is null then 'Fora da planilha do Bling'
            else 'Transferir' end as situacao,
       b.saldo as saldo_bling,               -- vazio = SKU não veio na planilha do Bling
       coalesce(m.saldo, 0) as saldo_microvix,
       c.vendas_90d, c.vendas_30d, c.ultima_venda,
       ref.dia as data_bling, ref.dia_microvix as data_microvix
from curva c cross join ref
left join b on b.codigo = c.codigo
left join m on m.codigo = c.codigo;

revoke all on public.v_lista_compra from anon;
grant select on public.v_lista_compra to authenticated;
