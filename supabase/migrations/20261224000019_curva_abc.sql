-- Curva ABC dos produtos (pedido do Gustavo em 24/12/2026) e dias de estoque de cada um.

-- Classe de cada produto vendido no período: A = os que somam 80% das vendas (inclui o que cruza os 80%),
-- B = até 95%, C = o resto. p_criterio: 'faturamento' ou 'unidades'. p_canais nulo = todos os canais.
create or replace function public.classificar_abc(p_inicio date, p_fim date, p_criterio text default 'faturamento', p_canais text[] default null)
returns table (codigo text, produto text, unidades numeric, faturamento numeric, posicao int, participacao numeric, acumulado numeric, classe text)
language sql stable security invoker set search_path = public as $$
with v as (
  select i.codigo, (array_agg(i.descricao order by i.data_emissao desc))[1] produto,
         sum(i.quantidade) unidades, sum(i.total) faturamento,
         case when p_criterio = 'unidades' then sum(i.quantidade) else sum(i.total) end valor
  from vendas_itens i
  where i.data_emissao >= p_inicio and i.data_emissao < p_fim + 1 and i.codigo <> ''
    and (p_canais is null or i.canal = any (p_canais))
  group by i.codigo
), s as (
  select v.*, row_number() over w posicao, sum(valor) over () geral, sum(valor) over w soma
  from v window w as (order by valor desc, v.codigo rows unbounded preceding)
)
select s.codigo, s.produto, s.unidades, s.faturamento, s.posicao::int,
       coalesce(s.valor * 100 / nullif(s.geral, 0), 0), coalesce(s.soma * 100 / nullif(s.geral, 0), 0),
       case when s.valor <= 0 then 'C'
            when s.soma - s.valor < s.geral * 0.80 then 'A'
            when s.soma - s.valor < s.geral * 0.95 then 'B' else 'C' end
from s
$$;

-- Tela Curva ABC: a classificação com o saldo atual e a venda por dia que consome esse saldo.
-- venda_dia é a média dos 90 dias até a data do estoque Bling, sem FULL e Amazon FBA (saem de outro estoque),
-- e não muda com o período nem com o canal escolhidos. saldo_bling nulo = produto fora da planilha do Bling.
create or replace function public.painel_abc(p_inicio date, p_fim date, p_criterio text default 'faturamento', p_canais text[] default null)
returns jsonb language sql stable security invoker set search_path = public as $$
with ref as (
  select (select max(data_referencia) from estoque_bling) bling, (select max(data_referencia) from estoque_microvix) microvix
), b as (
  select codigo, sum(quantidade) saldo from estoque_bling
  where data_referencia = (select bling from ref) and codigo <> '' group by codigo
), m as (
  select codigo, saldo from estoque_microvix where data_referencia = (select microvix from ref)
), g as (
  select i.codigo, sum(i.quantidade) / 90 por_dia
  from vendas_itens i join canais c on c.nome = i.canal
  where c.canal_principal is null
    and i.data_emissao >= (select bling from ref) - 89 and i.data_emissao < (select bling from ref) + 1
  group by i.codigo
)
select jsonb_build_object(
  'ultima_venda', (select max(data_emissao)::date from vendas_itens),
  'data_bling', (select bling from ref),
  'data_microvix', (select microvix from ref),
  'canais', (select coalesce(jsonb_agg(jsonb_build_object('nome', c.nome, 'estoque_proprio', c.canal_principal is null) order by c.ordem), '[]')
    from canais c where exists (select 1 from vendas_itens i where i.canal = c.nome and i.data_emissao >= p_inicio and i.data_emissao < p_fim + 1)),
  'produtos', (select coalesce(jsonb_agg(x order by x.posicao), '[]') from (
      select a.codigo, a.produto, a.unidades, a.faturamento, a.posicao, round(a.participacao, 4) participacao,
             round(a.acumulado, 4) acumulado, a.classe, b.saldo saldo_bling, coalesce(m.saldo, 0) saldo_microvix,
             round(coalesce(g.por_dia, 0), 6) venda_dia
      from classificar_abc(p_inicio, p_fim, p_criterio, p_canais) a
      left join b on b.codigo = a.codigo
      left join m on m.codigo = a.codigo
      left join g on g.codigo = a.codigo) x))
$$;

revoke execute on function public.classificar_abc(date, date, text, text[]), public.painel_abc(date, date, text, text[]) from public, anon;
grant execute on function public.classificar_abc(date, date, text, text[]), public.painel_abc(date, date, text, text[]) to authenticated;
